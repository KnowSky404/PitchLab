import Foundation
import Observation
import PitchLabCore

/// Explicitly saved completed summaries only. Not an exchange or CloudKit model.
struct VocalSummary: Codable, Equatable, Identifiable {
    enum Mode: String, Codable { case control, guided, delayed, unassisted }
    enum Outcome: String, Codable { case success, failure, unmeasurable }
    struct Trial: Codable, Equatable {
        let outcome: Outcome
        let coverage: Double
        var targetHz: Double?
        var replayed = false
        var changeCents: Double?
        var turnCents: Double?
        var consistency: Double?
        var sdCents: Double?
        var finalCents: Double?
        var meanAbsoluteCents: Double?
        var longestMs: Double?
    }
    let id: UUID
    let date: Date
    let mode: Mode
    let motion: String?
    let tolerance: Int?
    let holdMs: Int?
    let trials: [Trial]

    @MainActor init?(_ session: VocalPractice) {
        guard let result = session.completed, let finished = session.completedAt else { return nil }
        id = session.id
        date = finished
        switch session.exercise {
        case let .control(value):
            mode = .control
            motion = value.rawValue
            tolerance = nil
            holdMs = nil
        case let .matching(_, band, hold, policy):
            mode = switch policy {
            case .guided: .guided
            case .delayed: .delayed
            case .unassisted: .unassisted
            }
            motion = nil
            tolerance = band.rawValue
            holdMs = hold.rawValue
        }
        trials = result.map { item in
            switch item {
            case let .control(score):
                return Trial(outcome: Outcome(rawValue: score.outcome.rawValue) ?? .unmeasurable,
                             coverage: score.coverage, changeCents: score.changeCents, turnCents: score.turnCents,
                             consistency: score.consistency, sdCents: score.sdCents)
            case let .matching(hz, replayed, score):
                return Trial(outcome: Outcome(rawValue: score.outcome.rawValue) ?? .unmeasurable,
                             coverage: score.coverage, targetHz: hz, replayed: replayed, sdCents: score.sdCents,
                             finalCents: score.finalCents, meanAbsoluteCents: score.maeCents, longestMs: score.longestMs)
            }
        }
    }

    var valid: Bool {
        guard trials.count == (mode == .unassisted ? 3 : 1),
              trials.allSatisfy({ (0...1).contains($0.coverage) }) else { return false }
        if mode == .control {
            return motion.flatMap(VocalControl.Motion.init(rawValue:)) != nil && tolerance == nil &&
                holdMs == nil && trials.allSatisfy { $0.targetHz == nil && !$0.replayed }
        }
        return motion == nil && tolerance.flatMap(VocalMatching.Tolerance.init(rawValue:)) != nil &&
            holdMs.flatMap(VocalMatching.Hold.init(rawValue:)) != nil &&
            trials.allSatisfy { (65...1000).contains($0.targetHz ?? 0) && (!$0.replayed || mode == .guided) }
    }
}

@MainActor @Observable
final class VocalHistory {
    private(set) var summaries: [VocalSummary] = []
    private(set) var failed = false
    private let folder: URL
    private var file: URL { folder.appending(path: "vocal-summaries-v1.json") }
    private let limit = 50
    private enum Failure: Error { case invalid }

    static func live() -> VocalHistory {
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["PITCHLAB_TEST_HISTORY"], let id = UUID(uuidString: value) {
            return VocalHistory(folder: URL.temporaryDirectory.appending(path: id.uuidString + "-voice"))
        }
        #endif
        return VocalHistory(folder: URL.applicationSupportDirectory.appending(path: "PitchLabVocal"))
    }

    init(folder: URL) {
        self.folder = folder
        do { summaries = try read() }
        catch { failed = true }
    }

    private func read() throws -> [VocalSummary] {
        do {
            let directory = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directory.isDirectory == true, directory.isSymbolicLink == false else { throw Failure.invalid }
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false else { throw Failure.invalid }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // Only absence during lookup is a new history. A later read
            // failure or an unexpected path must block writes.
            return []
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 262_145), data.count <= 262_144 else {
            throw Failure.invalid
        }
        let saved = try JSONDecoder().decode([VocalSummary].self, from: data)
        guard saved.count <= limit, Set(saved.map(\.id)).count == saved.count,
              saved.allSatisfy(\.valid) else { throw Failure.invalid }
        return saved
    }

    func save(_ item: VocalSummary) {
        guard item.valid, !summaries.contains(where: { $0.id == item.id }) else { return }
        write(Array(([item] + summaries).prefix(limit)))
    }

    func delete(_ id: UUID) { write(summaries.filter { $0.id != id }) }

    private func write(_ items: [VocalSummary]) {
        guard !failed else { return }
        do {
            guard try read() == summaries else { throw Failure.invalid }
            var directory = folder
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try directory.setResourceValues(properties)
            let data = try JSONEncoder().encode(items)
            guard data.count <= 262_144 else { throw Failure.invalid }
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            summaries = items
        } catch { failed = true }
    }
}
