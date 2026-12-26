import Foundation
import PitchLabCore

/// Minimal checkpoint. The schema cannot hold answers, pitches, accuracy or response times.
struct DirectionAttempt: Equatable, Identifiable {
    enum Status: String { case incomplete, abandoned, invalid }

    let id: UUID
    let started: Int64
    let elapsed: Int64
    let mode: DirectionMode
    let level: Int
    let status: Status
    let answered: Int
    let valid: Int
    let invalid: Int

    var omissions: Int { mode.trialCount - answered }

    init?(_ round: DirectionRound, id: UUID, started: Int64, elapsed: Int64, for mode: DirectionMode = .practice) {
        guard round.mode == mode, round.attempted > 0 else { return nil }
        switch round.status {
        case .completed: return nil
        case .incomplete: status = .incomplete
        case .invalid: status = .invalid
        case .abandoned: status = .abandoned
        }
        self.id = id
        self.started = started
        self.elapsed = elapsed
        self.mode = mode
        level = round.level
        answered = round.answered
        valid = round.validPairs
        invalid = round.invalidPairs
    }

    var line: String {
        "\(id.uuidString):\(started):\(mode.rawValue):\(level):\(status.rawValue):\(answered):\(valid):\(invalid):\(elapsed)"
    }

    init(line: String, for expected: DirectionMode) throws {
        let fields = line.components(separatedBy: ":")
        guard fields.count == 9, let id = UUID(uuidString: fields[0]),
              let started = Int64(fields[1]), (0...253402300799).contains(started),
              let mode = DirectionMode(rawValue: fields[2]), mode == expected,
              let elapsed = Int64(fields[8]), (0...253402300799).contains(elapsed),
              let level = Int(fields[3]), DirectionRound.levels.contains(level),
              let status = Status(rawValue: fields[4]),
              let answered = Int(fields[5]), (0..<mode.trialCount).contains(answered),
              let valid = Int(fields[6]), (answered...answered + 1).contains(valid),
              let invalid = Int(fields[7]), (0...1).contains(invalid),
              (1...answered + 1).contains(valid + invalid),
              status == .incomplete || valid == answered,
              status != .invalid || invalid == 1 else { throw ManualError.invalid }
        self.id = id
        self.started = started
        self.elapsed = elapsed
        self.mode = mode
        self.level = level
        self.status = status
        self.answered = answered
        self.valid = valid
        self.invalid = invalid
    }
}

/// One main-actor writer in the private sandbox. Compare the last checkpoint
/// before every update so a deleted or replaced row cannot be recreated.
@MainActor
struct DirectionAttempts {
    let root: URL
    static let capacity = 32
    let mode: DirectionMode

    init(root: URL, mode: DirectionMode = .practice) {
        self.root = root
        self.mode = mode
    }

    // Keep the v1 practice directory byte-compatible. A different mode
    // cannot consume its capacity, block recovery or be accepted on read.
    private var directoryName: String { mode == .practice ? "direction-attempts" : "direction-assessments" }

    private var file: CheckpointFile<DirectionAttempt> {
        CheckpointFile(root: root, directoryName: directoryName, capacity: Self.capacity,
                       line: { $0.line }, parse: { try DirectionAttempt(line: $0, for: mode) }) { old, next in
            old.status == .incomplete && next.started == old.started &&
                next.mode == old.mode && next.level == old.level &&
                next.elapsed >= old.elapsed && next.answered >= old.answered
        }
    }

    func publishedIDs() throws -> [UUID] { try file.publishedIDs() }
    func load() throws -> [DirectionAttempt] { try file.load() }

    func replace(_ old: DirectionAttempt?, with next: DirectionAttempt?) throws {
        try file.replace(old, with: next)
    }
}

struct AttemptList: Equatable {
    var rows: [DirectionAttempt] = []
    var conflicts: Set<UUID> = []
}

/// The first play must be explicitly authorized. On a transient update
/// failure retain the last verified value for a later exact-match cleanup.
/// Never turn a failed update into a new insertion.
@MainActor
struct AttemptWriter {
    private(set) var checkpoint: DirectionAttempt?

    mutating func update(
        _ next: DirectionAttempt?, begin: Bool = false, in log: DirectionAttempts
    ) throws {
        guard begin ? checkpoint == nil && next != nil : checkpoint != nil else { return }
        defer {
            if next?.status != .incomplete { checkpoint = nil }
        }
        try log.replace(checkpoint, with: next)
        checkpoint = next
    }
}
