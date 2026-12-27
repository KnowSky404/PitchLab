/// Web H1 and H2. Every onset, including the second group's, uses one origin.
public struct RhythmPractice: Sendable {
    public static let bpm = 90
    public static let count = 8
    public static let version = 1
    public static let replayLimit = 2

    public enum Kind: CaseIterable, Sendable {
        case beat, patterns
        public var protocolID: String { self == .beat ? "beat" : "rhythm-patterns" }
        public var choices: [Choice] { self == .beat ? [.early, .late] : [.same, .different] }
        public var finishMs: Double { milliseconds(self == .beat ? 5 : 9) }
    }

    public enum Choice: String, Sendable { case early, late, same, different }
    public enum Pattern: CaseIterable, Sendable {
        case steady, delayed
        public var beats: [Double] { [0, 1, self == .steady ? 2 : 2.5, 3] }
        fileprivate func grid(offset: Double) -> [Double] { beats.map { milliseconds(offset + $0) } }
    }

    public enum Explanation: Equatable, Sendable {
        case beat(early: Bool)
        case patterns(Pattern, Pattern)

        public var target: Choice {
            switch self {
            case .beat(let early): early ? .early : .late
            case .patterns(let first, let second): first == second ? .same : .different
            }
        }
    }

    public struct Feedback: Sendable {
        public let explanation: Explanation
        public let choice: Choice
        public var correct: Bool { choice == explanation.target }
    }

    public struct Prompt: Equatable, Sendable {
        public let onsetsMs: [Double]
        public let finishMs: Double
        fileprivate let explanation: Explanation

        init(kind: Kind, onsetsMs: [Double]) throws {
            self.onsetsMs = onsetsMs
            finishMs = kind.finishMs
            switch kind {
            case .beat:
                guard onsetsMs.count == 5,
                      onsetsMs.prefix(4).elementsEqual(Pattern.steady.grid(offset: 0)),
                      [milliseconds(3.75), milliseconds(4.25)].contains(onsetsMs[4])
                else { throw ListeningError.note }
                explanation = .beat(early: onsetsMs[4] < milliseconds(4))
            case .patterns:
                guard onsetsMs.count == 8,
                      let first = Pattern.allCases.first(where: { onsetsMs.prefix(4).elementsEqual($0.grid(offset: 0)) }),
                      let second = Pattern.allCases.first(where: { onsetsMs.suffix(4).elementsEqual($0.grid(offset: 5)) })
                else { throw ListeningError.note }
                explanation = .patterns(first, second)
            }
        }
    }

    private static func milliseconds(_ beats: Double) -> Double { beats * 60_000 / Double(bpm) }

    private let prompts: [Prompt]
    public let kind: Kind
    public private(set) var phase = ListeningPhase.playing
    public private(set) var index = 0
    public private(set) var replays = 0
    public private(set) var feedback: Feedback?
    public var remaining: Int { Self.count - index - (feedback == nil ? 0 : 1) }
    public var canReplay: Bool { phase == .ready && replays < Self.replayLimit }
    public var playingPrompt: Prompt? { phase == .playing ? prompts[index] : nil }

    public init(kind: Kind, draw: () -> UInt32 = { .random(in: .min ... .max) }) throws {
        self.kind = kind
        var block: [Prompt] = []
        for choice in kind.choices {
            for i in 0..<4 {
                let times: [Double]
                switch choice {
                case .early, .late:
                    times = Pattern.steady.grid(offset: 0) + [Self.milliseconds(choice == .early ? 3.75 : 4.25)]
                case .same, .different:
                    // AA, BB, AA, BB, AB, BA, AB, BA before shuffling.
                    let first: Pattern = i.isMultiple(of: 2) ? .steady : .delayed
                    let other: Pattern = first == .steady ? .delayed : .steady
                    times = first.grid(offset: 0) + (choice == .same ? first : other).grid(offset: 5)
                }
                let prompt = try Prompt(kind: kind, onsetsMs: times)
                guard prompt.explanation.target == choice else { throw ListeningError.note }
                block.append(prompt)
            }
        }
        for i in stride(from: block.count - 1, through: 1, by: -1) {
            block.swapAt(i, try sampleIndex(i + 1, draw))
        }
        prompts = block
    }

    public mutating func ended() throws {
        guard phase == .playing else { throw ListeningError.transition }
        phase = .ready
    }

    public mutating func more() throws {
        if phase == .next {
            index += 1
            feedback = nil
            replays = 0
        } else {
            guard canReplay else { throw ListeningError.transition }
            replays += 1
        }
        phase = .playing
    }

    public mutating func answer(_ choice: Choice) throws {
        guard phase == .ready, kind.choices.contains(choice) else { throw ListeningError.transition }
        feedback = Feedback(explanation: prompts[index].explanation, choice: choice)
        phase = index + 1 == prompts.count ? .done : .next
    }
}
