import Foundation
import PitchLabCore

/// No exercise payload, stimulus, answers, trial timestamps or measured values.
struct VocalAttempt: Identifiable, Equatable {
    enum Kind: String {
        case control, guided, delayed, unassisted
        var planned: Int { self == .unassisted ? 3 : 1 }

        init(_ exercise: VocalRound.Exercise) {
            switch exercise {
            case .control: self = .control
            case .matching(_, _, _, .guided): self = .guided
            case .matching(_, _, _, .delayed): self = .delayed
            case .matching(_, _, _, .unassisted): self = .unassisted
            }
        }
    }

    enum Status: String { case incomplete, invalid, abandoned }
    enum Stage: String { case opened, reference, guarding, responding, unknown }

    let id: UUID
    let started: Int64
    let kind: Kind
    let status: Status
    let stage: Stage
    let finished: Int
    let elapsed: Int64

    var line: String {
        "\(id.uuidString):\(started):\(kind.rawValue):\(status.rawValue):\(stage.rawValue):\(finished):\(elapsed)"
    }

    // Web VocalRun clamps duration to the finished response windows, even
    // when buffered frames are processed faster than the wall clock.
    static func minimumSeconds(_ finished: Int) -> Int64 {
        Int64(Double(finished) * VocalResponseTrace.responseMs / 1_000)
    }

    static func parse(_ line: String) throws -> Self {
        let fields = line.components(separatedBy: ":")
        guard fields.count == 7, let id = UUID(uuidString: fields[0]),
              let started = Int64(fields[1]), (0...253402300799).contains(started),
              let kind = Kind(rawValue: fields[2]), let status = Status(rawValue: fields[3]),
              let stage = Stage(rawValue: fields[4]),
              let count = Int(fields[5]), (0..<kind.planned).contains(count),
              let seconds = Int64(fields[6]), (minimumSeconds(count)...253402300799).contains(seconds),
              (status == .incomplete) == (stage == .opened),
              status != .incomplete || (count == 0 && seconds == 0),
              kind != .control || ![.reference, .guarding].contains(stage)
        else { throw ManualError.invalid }
        return Self(id: id, started: started, kind: kind, status: status,
                    stage: stage, finished: count, elapsed: seconds)
    }
}

@MainActor
struct VocalAttempts {
    let root: URL
    private var file: CheckpointFile<VocalAttempt> {
        CheckpointFile(root: root, directoryName: "vocal-attempts", capacity: 32,
                       line: { $0.line }, parse: VocalAttempt.parse) { old, next in
            old.status == .incomplete && next.status != .incomplete &&
                old.started == next.started && old.kind == next.kind
        }
    }

    func publishedIDs() throws -> [UUID] { try file.publishedIDs() }
    func load() throws -> [VocalAttempt] { try file.load() }

    func replace(_ old: VocalAttempt?, with next: VocalAttempt?) throws {
        guard old != nil || next?.status == .incomplete else { throw ManualError.conflict }
        try file.replace(old, with: next)
    }
}
