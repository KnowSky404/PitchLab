import Foundation
import PitchLabCore

/// Bounded, device-local practice evidence. Not an archive, sync payload, or import format.
struct PracticeDetailFolder {
    enum Failure: Error { case unsafePath }

    enum ClearResult: Equatable {
        case none, cleared, incomplete
    }

    static let limit = 50
    private static let maxBytes = 16_384
    let url: URL

    enum Answer: String, Codable, Sendable {
        case higher, lower

        init(_ value: DirectionAnswer) { self = value == .higher ? .higher : .lower }
        var direction: DirectionAnswer { self == .higher ? .higher : .lower }
    }

    struct Trial: Codable, Identifiable, Sendable {
        let id: Int
        let firstHz: Double
        let secondHz: Double
        let cents: Int
        let response: Answer
        let elapsedMs: Double
        let replays: Int

        var direction: DirectionAnswer { secondHz > firstHz ? .higher : .lower }
        var correct: Bool { response.direction == direction }

        init(_ trial: DirectionRound.PracticeTrial) {
            id = trial.id
            firstHz = trial.pair.firstHz
            secondHz = trial.pair.secondHz
            cents = trial.feedback.signedCents
            response = Answer(trial.feedback.response)
            elapsedMs = trial.feedback.responseTimeMs
            replays = trial.feedback.replayCount
        }

        func agrees(with entry: HistoryEntry, index: Int) -> Bool {
            guard id == index, (110...880).contains(firstHz), (110...880).contains(secondHz),
                  cents == (direction == .higher ? entry.level : -entry.level),
                  abs(1200 * log2(secondHz / firstHz) - Double(cents)) < 0.001,
                  elapsedMs.isFinite, elapsedMs >= 0,
                  replays >= 0 else { return false }
            return true
        }
    }

    struct Detail: Codable {
        private let version: Int
        private let summary: HistoryEntry
        let trials: [Trial]
        let conditions: PracticeConditions?

        init(summary: HistoryEntry, trials: [Trial], conditions: PracticeConditions?) {
            version = 1
            self.summary = summary
            self.trials = trials
            self.conditions = conditions
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            version = try fields.decode(Int.self, forKey: .version)
            summary = try fields.decode(HistoryEntry.self, forKey: .summary)
            trials = try fields.decode([Trial].self, forKey: .trials)
            // Legacy or unreadable evidence cannot invalidate otherwise sound trial detail.
            if let evidence = try? fields.decode(PracticeConditions.self, forKey: .conditions),
               Self.matchesGenerator(trials, level: summary.level) {
                conditions = evidence
            } else {
                conditions = nil
            }
        }

        /// A pair valid in isolation can still be impossible for the shared reference range.
        /// Only comparison needs this stricter check. Legacy trial review still uses agrees.
        private static func matchesGenerator(_ trials: [Trial], level: Int) -> Bool {
            let ratio = exp2(Double(level) / 1200)
            let low = 110 * ratio
            let high = 880 / ratio
            guard trials.count == 10, low < high else { return false }
            // Allow a few binary rounding steps for division, pow and multiplication at the endpoints.
            let range = (low - 4 * low.ulp)...(high + 4 * high.ulp)
            return trials.allSatisfy { trial in
                guard range.contains(trial.firstHz),
                      let transposed = try? Pitch.transpose(trial.firstHz, byCents: Double(trial.cents))
                else { return false }
                let expected = min(880, max(110, transposed))
                return abs(trial.secondHz - expected) <= 4 * expected.ulp
            }
        }

        func agrees(with entry: HistoryEntry) -> Bool {
            entry.mode == .practice && version == 1 && summary == entry &&
                trials.count == entry.total &&
                trials.enumerated().allSatisfy { $0.element.agrees(with: entry, index: $0.offset + 1) } &&
                trials.count(where: \.correct) == entry.correct &&
                trials.count { $0.direction == .higher } == entry.total / 2
        }
    }

    func file(_ id: UUID) -> URL { url.appending(path: id.uuidString + ".json") }

    // A short read can end on a valid JSON prefix. Require the entire bounded file.
    static func readComplete(_ path: URL, maximum: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: path) else { return nil }
        defer { try? handle.close() }
        do {
            let length = try handle.seekToEnd()
            guard length > 0, length <= maximum else { return nil }
            try handle.seek(toOffset: 0)
            guard let data = try handle.read(upToCount: Int(length) + 1),
                  data.count == Int(length) else { return nil }
            return data
        } catch { return nil }
    }

    func load(_ entry: HistoryEntry) -> Detail? {
        let path = file(entry.id)
        guard (try? isSafeDirectory()) == true,
              (try? isSafeRegularFile(path)) == true,
              let data = Self.readComplete(path, maximum: Self.maxBytes),
              let detail = try? JSONDecoder().decode(Detail.self, from: data),
              detail.agrees(with: entry) else { return nil }
        return detail
    }

    /// The caller has already written the unchanged summary on this device.
    /// Create nothing if the bound cannot be enforced or attachment is ambiguous.
    func save(
        _ trials: [DirectionRound.PracticeTrial], for entry: HistoryEntry,
        device: HistoryFolder, conditions: PracticeConditions?
    ) throws {
        let detail = Detail(summary: entry, trials: trials.map(Trial.init), conditions: conditions)
        let bytes = try JSONEncoder().encode(detail)
        guard bytes.count <= Self.maxBytes, detail.agrees(with: entry) else { return }
        guard try device.load(entry.id) == entry else { return }

        var directory = url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try isSafeDirectory() else { throw Failure.unsafePath }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        let recognized = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil }
        guard try recognized.allSatisfy(isSafeRegularFile) else { throw Failure.unsafePath }
        // Read at most the summaries that already have sidecars, not the full
        // history. Abort rather than prune when a backing row cannot be verified.
        let ids = Set(recognized.compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) } + [entry.id])
        let native = try ids.compactMap { id -> HistoryEntry? in
            do { return try device.load(id) }
            catch CocoaError.fileReadNoSuchFile { return nil }
        }
        let kept = Set(native.filter { $0.mode == .practice }
            .sorted {
                $0.completedAt == $1.completedAt ? $0.id.uuidString > $1.id.uuidString : $0.completedAt > $1.completedAt
            }
            .prefix(Self.limit).map { file($0.id).lastPathComponent })
        for candidate in recognized where !kept.contains(candidate.lastPathComponent) {
            guard try isSafeRegularFile(candidate) else { throw Failure.unsafePath }
            try FileManager.default.removeItem(at: candidate)
        }
        guard kept.contains(file(entry.id).lastPathComponent) else { return }
        try bytes.write(to: file(entry.id), options: [.atomic, .completeFileProtection])
    }

    /// A user-confirmed deletion affects only this exact, flat sidecar namespace.
    /// Preflight the whole set; a removal or verification failure is never success.
    func clear(remove: (URL) throws -> Void = FileManager.default.removeItem(at:)) -> ClearResult {
        do {
            let entries = try clearCandidates()
            guard !entries.isEmpty else { return .none }
            for path in entries {
                guard try isSafeDirectory(), try isSafeRegularFile(path) else { return .incomplete }
                try remove(path)
            }
            guard try clearCandidates().isEmpty else { return .incomplete }
            return .cleared
        } catch {
            // Removal can fail after some files are gone. Do not say everything
            // remains, and do not infer success from the absence of an error.
            return .incomplete
        }
    }

    private func clearCandidates() throws -> [URL] {
        do {
            guard try isSafeDirectory() else { throw Failure.unsafePath }
        } catch CocoaError.fileReadNoSuchFile {
            // A dangling symlink still exists as a directory entry. Check its
            // parent without opening or resolving it before treating this as empty.
            let parent = url.deletingLastPathComponent()
            do {
                let attributes = try parent.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                guard attributes.isDirectory == true, attributes.isSymbolicLink == false else {
                    throw Failure.unsafePath
                }
                let siblings = try FileManager.default.contentsOfDirectory(atPath: parent.path)
                guard !siblings.contains(url.lastPathComponent) else { throw Failure.unsafePath }
                return []
            } catch CocoaError.fileReadNoSuchFile {
                return []
            }
        }
        let entries = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        guard try entries.allSatisfy({ path in
            guard let id = UUID(uuidString: path.deletingPathExtension().lastPathComponent),
                  path.lastPathComponent == file(id).lastPathComponent else { return false }
            return try isSafeRegularFile(path)
        }) else { throw Failure.unsafePath }
        return entries.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private func isSafeDirectory() throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private func isSafeRegularFile(_ path: URL) throws -> Bool {
        let values = try path.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        return values.isRegularFile == true && values.isSymbolicLink == false
    }
}
