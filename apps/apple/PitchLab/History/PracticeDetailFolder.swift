import Darwin
import Foundation
import PitchLabCore

/// Bounded local Direction evidence. Each mode has its own private folder. Not an archive, sync payload, or import format.
struct PracticeDetailFolder {
    enum Failure: Error { case unsafePath }

    enum ClearResult: Equatable {
        case none, cleared, incomplete
    }

    static let limit = 50
    private static let stagingName = ".pending-answers-v2"
    private static let maxBytes = 16_384
    let url: URL

    enum Answer: String, Codable, Sendable {
        case higher, lower

        init(_ value: DirectionAnswer) { self = value == .higher ? .higher : .lower }
        var direction: DirectionAnswer { self == .higher ? .higher : .lower }
    }

    struct Trial: Codable, Equatable, Identifiable, Sendable {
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
        fileprivate static func matchesGenerator(_ trials: [Trial], level: Int) -> Bool {
            let ratio = exp2(Double(level) / 1200)
            let low = 110 * ratio
            let high = 880 / ratio
            guard low < high else { return false }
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
            version == 1 && summary == entry &&
                trials.count == entry.total &&
                trials.enumerated().allSatisfy { $0.element.agrees(with: entry, index: $0.offset + 1) } &&
                trials.count(where: \.correct) == entry.correct &&
                trials.count { $0.direction == .higher } == entry.total / 2
        }
    }

    func file(_ id: UUID) -> URL { url.appending(path: id.uuidString + ".json") }

    // The native v2 receipt has a distinct prefix so the permissive v1
    // practice reader cannot consume a damaged or downgraded v2 document.
    struct Receipt: Codable, Equatable {
        let profile: String
        let summary: HistoryEntry
        let volume: Double
        let gain: Double
        let trials: [Trial]

        static func profile(_ mode: DirectionMode, simulated: Bool) -> String {
            "apple-pitch-direction-\(mode.rawValue)-v1" + (simulated ? "-simulated" : "")
        }

        func encoded() throws -> Data {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            return Data("2\n".utf8) + (try encoder.encode(self))
        }

        func verified(for entry: HistoryEntry) -> Detail? {
            var simulated = false
            #if DEBUG && targetEnvironment(simulator)
            simulated = profile == Self.profile(entry.mode, simulated: true)
            #endif
            guard profile == Self.profile(entry.mode, simulated: simulated),
                  summary == entry, (0.01...1).contains(volume), gain == 0.16 * volume,
                  trials.count == entry.total, Detail.matchesGenerator(trials, level: entry.level),
                  entry.mode == .practice || trials.allSatisfy({ $0.replays == 0 })
            else { return nil }
            let comparable = !simulated && entry.mode == .practice
            let detail = Detail(summary: entry, trials: trials,
                                conditions: comparable ? PracticeConditions(volume: volume) : nil)
            return detail.agrees(with: entry) ? detail : nil
        }
    }

    // Refuse linked parents, hard links, oversized rows and short reads.
    static func readComplete(_ path: URL, maximum: Int) -> Data? {
        guard let fd = try? DirectionFileInput.descriptor(for: path, flags: O_RDONLY) else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (1...maximum).contains(Int(info.st_size)),
              let bytes = try? DirectionFileInput.verifiedBytes(path, cancellable: false),
              bytes.count == info.st_size else { return nil }
        return bytes
    }

    func load(_ entry: HistoryEntry) -> Detail? {
        guard let data = Self.readComplete(file(entry.id), maximum: Self.maxBytes) else { return nil }
        if data.starts(with: "2\n".utf8) {
            guard let receipt = try? JSONDecoder().decode(Receipt.self, from: data.dropFirst(2)),
                  (try? receipt.encoded()) == data else { return nil }
            return receipt.verified(for: entry)
        }
        guard entry.mode == .practice,
              let detail = try? JSONDecoder().decode(Detail.self, from: data),
              detail.agrees(with: entry) else { return nil }
        return detail
    }

    /// A pre-consent v1 detail remains readable, but is never portable.
    func portableAnswer(for entry: HistoryEntry) throws -> Receipt? {
        let path = file(entry.id)
        let bytes: Data
        do { bytes = try DirectionFileInput.verifiedBytes(path) }
        catch ManualError.missing { return nil }
        guard bytes.count <= Self.maxBytes else { throw ManualError.tooLarge }
        guard bytes.starts(with: "2\n".utf8) else {
            guard entry.mode == .practice, try JSONDecoder().decode(Detail.self, from: bytes).agrees(with: entry)
            else { throw ManualError.invalid }
            return nil
        }
        let answer = try JSONDecoder().decode(Receipt.self, from: bytes.dropFirst(2))
        guard try answer.encoded() == bytes, answer.verified(for: entry) != nil else { throw ManualError.invalid }
        return answer
    }

    // Never make room by deleting existing answers. One exclusive publication
    // after the independently saved score, with no retry on a duplicate ID.
    @MainActor
    func save(_ round: DirectionRound, for entry: HistoryEntry, device: HistoryFolder,
              playback: PracticePlayback, scope: UUID) throws {
        guard let volume = playback.retainedVolume(for: round, id: entry.id, scope: scope),
              let trials = round.completedAnswerTrials, entry.mode == round.mode,
              entry.level == round.level, entry.correct == round.result?.correct,
              let score = Self.readComplete(device.file(entry.id), maximum: 1024),
              try JSONDecoder().decode(HistoryEntry.self, from: score) == entry else { return }
        let receipt = Receipt(profile: Receipt.profile(entry.mode, simulated: playback.simulated),
                              summary: entry, volume: volume, gain: 0.16 * volume, trials: trials.map(Trial.init))
        let bytes = try receipt.encoded()
        guard bytes.count <= Self.maxBytes, receipt.verified(for: entry) != nil else { return }

        let parent = try DirectionFileInput.descriptor(for: url.deletingLastPathComponent(), flags: O_DIRECTORY | O_RDONLY)
        defer { close(parent) }
        guard mkdirat(parent, url.lastPathComponent, 0o700) == 0 || errno == EEXIST else { throw Failure.unsafePath }
        let dir = try DirectionFileInput.descriptor(for: url, flags: O_DIRECTORY | O_RDONLY)
        defer { close(dir) }
        var directory = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        // Only this reserved, unpublished scratch file can survive a crash.
        // No published row (including legacy files) is ever evicted.
        let stage = Self.stagingName
        var pending = stat()
        if fstatat(dir, stage, &pending, AT_SYMLINK_NOFOLLOW) == 0 {
            guard pending.st_mode & S_IFMT == S_IFREG, pending.st_nlink == 1,
                  pending.st_size <= Self.maxBytes, unlinkat(dir, stage, 0) == 0
            else { throw Failure.unsafePath }
        } else if errno != ENOENT { throw Failure.unsafePath }
        guard try clearCandidates().count < Self.limit else { return }
        let path = directory.appending(path: stage)
        try bytes.write(to: path, options: [.withoutOverwriting, .completeFileProtection])
        defer { unlinkat(dir, stage, 0) }
        guard Self.readComplete(path, maximum: Self.maxBytes) == bytes,
              Self.readComplete(device.file(entry.id), maximum: 1024) == score,
              renameatx_np(dir, stage, dir, file(entry.id).lastPathComponent, UInt32(RENAME_EXCL)) == 0
        else { throw Failure.unsafePath }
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
            if path.lastPathComponent == Self.stagingName { return try isSafeRegularFile(path) }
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
