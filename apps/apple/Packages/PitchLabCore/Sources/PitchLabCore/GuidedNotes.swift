/// Reference-assisted note identification. Targets stay private during assessment.
public struct GuidedNotes: Sendable {
    public static let protocolID = "guided-notes"
    public static let version = 1
    public static let reference = 60
    public static let replayLimit = 2

    public enum Choices: CaseIterable, Sendable {
        case two, three
        public var notes: [Int] { self == .two ? [64, 67] : [62, 65, 69] }

        public func preview(_ midi: Int) throws -> Note {
            guard midi == reference || notes.contains(midi) else { throw ListeningError.note }
            return try Note(midi: midi)
        }
    }

    public enum Mode: CaseIterable, Sendable {
        case practice, assessment
        public var repetitions: Int { self == .practice ? 4 : 8 }
    }

    public struct Trial: Sendable, Equatable {
        public let target, answer: Int
        public var hit: Bool { target == answer }
    }

    public struct Row: Sendable {
        public let target, correct, total: Int
        public let mistakes: [Int: Int]
        public var errors: Int { total - correct }
    }

    public struct Report: Sendable {
        public let rows: [Row]
        public let trials: [Trial]
        public var correct: Int { trials.filter(\.hit).count }
    }

    public let choices: Choices
    public let mode: Mode
    private let targets: [Note]
    private let referenceHz: Double
    private var trials: [Trial] = []
    public private(set) var phase = ListeningPhase.playing
    public private(set) var replays = 0
    public var count: Int { targets.count }
    public var answered: Int { trials.count }
    public var canReplay: Bool { phase == .ready && mode == .practice && replays < Self.replayLimit }
    public var playingPair: ListeningPair? {
        phase == .playing ? ListeningPair(referenceHz, targets[answered].frequency) : nil
    }
    public var feedback: Trial? {
        phase == .done || (phase == .next && mode == .practice) ? trials.last : nil
    }

    public init(choices: Choices, mode: Mode, draw: () -> UInt32 = { .random(in: .min ... .max) }) throws {
        self.choices = choices
        self.mode = mode
        referenceHz = try choices.preview(Self.reference).frequency
        var notes = try choices.notes.flatMap {
            Array(repeating: try choices.preview($0), count: mode.repetitions)
        }
        // As in the Web writer, discard the incomplete tail before taking a remainder.
        func index(_ n: UInt64) throws -> Int {
            let size: UInt64 = 1 << 32
            for _ in 0..<32 {
                let word = UInt64(draw())
                if word < size - size % n { return Int(word % n) }
            }
            throw ListeningError.randomness
        }
        for i in stride(from: notes.count - 1, through: 1, by: -1) {
            notes.swapAt(i, try index(UInt64(i + 1)))
        }
        targets = notes
    }

    public mutating func ended() throws {
        guard phase == .playing else { throw ListeningError.transition }
        phase = .ready
    }

    public mutating func more() throws {
        guard phase == .next || canReplay else { throw ListeningError.transition }
        replays = phase == .next ? 0 : replays + 1
        phase = .playing
    }

    public mutating func answer(_ choice: Int) throws {
        guard phase == .ready, choices.notes.contains(choice) else { throw ListeningError.transition }
        trials.append(Trial(target: targets[answered].midi, answer: choice))
        phase = answered == count ? .done : .next
    }

    public var report: Report? {
        guard phase == .done, answered == count else { return nil }
        var rows: [Row] = []
        for target in choices.notes {
            let replies = trials.filter { $0.target == target }
            guard replies.count == mode.repetitions else { return nil }
            var mistakes: [Int: Int] = [:]
            for note in choices.notes where note != target {
                mistakes[note] = replies.filter { $0.answer == note }.count
            }
            let correct = replies.filter(\.hit).count
            guard mistakes.values.reduce(0, +) + correct == replies.count else { return nil }
            rows.append(Row(target: target, correct: correct, total: replies.count, mistakes: mistakes))
        }
        return Report(rows: rows, trials: trials)
    }
}
