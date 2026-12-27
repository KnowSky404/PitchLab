import Foundation

/// A short-lived lookup for Home. Never search past a missing or ambiguous observation.
struct PracticeComparison: Hashable, Sendable {
    private let device: URL
    private let details: URL
    private let revision: UUID
    // Account invalidation can leave the same two local rows visible again.
    private let accessGeneration: UUID
    private let usingCloudArchive: Bool
    private let candidates: [HistoryEntry]

    init?(
        recent: [HistoryEntry], scopedIDs: Set<UUID>,
        device: URL, details: URL, revision: UUID, accessGeneration: UUID, usingCloudArchive: Bool
    ) {
        guard let latest = recent.first else { return nil }
        var rows: [HistoryEntry] = []
        var seen = Set<UUID>()
        // The extra row in recent detects a tie at the search boundary.
        for (index, row) in recent.prefix(PracticeDetailFolder.limit).enumerated() {
            guard row.level == latest.level else { continue }
            guard row.mode == .practice, seen.insert(row.id).inserted, !scopedIDs.contains(row.id),
                  index == 0 || recent[index - 1].completedAt > row.completedAt,
                  index + 1 == recent.count || row.completedAt > recent[index + 1].completedAt
            else { break }
            rows.append(row)
        }
        guard rows.count >= 2 else { return nil }
        self.device = device
        self.details = details
        self.revision = revision
        self.accessGeneration = accessGeneration
        self.usingCloudArchive = usingCloudArchive
        candidates = rows
    }

    // Equality also includes the complete rows and storage locations.
    func hash(into hasher: inout Hasher) {
        hasher.combine(revision)
        hasher.combine(accessGeneration)
        hasher.combine(usingCloudArchive)
        for row in candidates { hasher.combine(row.id) }
    }

    struct Point: Equatable, Sendable {
        let completedAt: Date
        let correct: Int
        let total: Int
    }

    struct Series: Sendable {
        let chronological: [Point]
        let level: Int
        let volume: Double
        var previousCorrect: Int { chronological[chronological.count - 2].correct }

        #if DEBUG && targetEnvironment(simulator)
        // A presentation-only example. Never insert it into history or the comparison reader.
        static var silentExample: Self? {
            guard let id = SilentDirectionPlayback.session,
                  ProcessInfo.processInfo.arguments.contains("--pitchlab-advice-example=" + id) else { return nil }
            return Self(newestFirst: [
                Point(completedAt: Date(timeIntervalSince1970: 2), correct: 9, total: 10),
                Point(completedAt: Date(timeIntervalSince1970: 1), correct: 10, total: 10)
            ], level: 200, volume: 0.35)
        }
        #endif

        fileprivate init?(newestFirst points: [Point], level: Int, volume: Double) {
            guard points.count >= 2 else { return nil }
            chronological = points.reversed()
            self.level = level
            self.volume = volume
        }
    }

    func series() async -> Series? {
        await Reader().read(self)
    }

    /// Check after the reader returns, in the same main-actor turn as the view update.
    /// The current snapshot uses only resident summaries and visibility state.
    @MainActor
    func mayPresent(in history: HistoryStore, sceneActive: Bool) -> Bool {
        !Task.isCancelled && sceneActive && history.homePractices()?.comparison == self
    }

    /// A separate actor keeps bounded, per-ID file checks off the main actor.
    private actor Reader {
        func read(_ request: PracticeComparison) -> Series? {
            let folder = PracticeDetailFolder(url: request.details)
            let device = HistoryFolder(url: request.device)
            var baseline: PracticeConditions?
            var points: [Point] = []
            for row in request.candidates {
                guard !Task.isCancelled else { return nil }
                // Stop at the first gap. Preserve a newer verified pair but
                // never fill its history with a result from beyond the gap.
                guard matchesSummary(row, in: device),
                      let evidence = folder.load(row)?.conditions else { break }
                if let baseline {
                    guard evidence == baseline else { continue }
                } else {
                    baseline = evidence
                }
                points.append(Point(completedAt: row.completedAt, correct: row.correct, total: row.total))
                if points.count == 5 { break }
            }
            guard !Task.isCancelled, let baseline, let latest = request.candidates.first else { return nil }
            return Series(newestFirst: points, level: latest.level, volume: baseline.volume)
        }

        // A manual import has no matching original device summary. Read a bounded
        // snapshot of the exact file, never enumerate the archive or follow a link.
        private func matchesSummary(_ row: HistoryEntry, in device: HistoryFolder) -> Bool {
            let path = device.file(row.id)
            guard let dir = try? device.url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  dir.isDirectory == true, dir.isSymbolicLink == false,
                  let file = try? path.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  file.isRegularFile == true, file.isSymbolicLink == false,
                  let data = PracticeDetailFolder.readComplete(path, maximum: 1024) else { return false }
            return (try? JSONDecoder().decode(HistoryEntry.self, from: data)) == row
        }
    }
}
