/// In-memory practice shared by the two Web gap exercises. No aggregate or answer history.
public struct GapPractice<Choice: Equatable & Sendable>: Sendable {
    public static var replayLimit: Int { 2 }
    public static var version: Int { 1 }

    struct Prompt: Sendable {
        let pairs: [ListeningPair]
        let target: Choice
    }

    public struct Feedback: Sendable {
        public let target, choice: Choice
        public var correct: Bool { target == choice }
    }

    private let prompts: [Prompt]
    public let choices: [Choice]
    public private(set) var phase = ListeningPhase.playing
    public private(set) var index = 0
    public private(set) var replays = 0
    public private(set) var feedback: Feedback?
    public var count: Int { prompts.count }
    public var remaining: Int { count - index - (feedback == nil ? 0 : 1) }
    public var canReplay: Bool { phase == .ready && replays < Self.replayLimit }
    public var playingPairs: [ListeningPair] { phase == .playing ? prompts[index].pairs : [] }

    init(choices: [Choice], draw: () -> UInt32, make: (Choice) throws -> Prompt) throws {
        self.choices = choices
        // Draw all starts in category order before the whole-block shuffle.
        var block: [Prompt] = []
        for choice in choices {
            for _ in 0..<4 {
                let prompt = try make(choice)
                guard prompt.target == choice else { throw ListeningError.note }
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
        guard phase == .ready, choices.contains(choice) else { throw ListeningError.transition }
        feedback = Feedback(target: prompts[index].target, choice: choice)
        phase = index + 1 == count ? .done : .next
    }
}

/// Reject the incomplete tail of the UInt32 range before reducing modulo count.
func sampleIndex(_ count: Int, _ draw: () -> UInt32) throws -> Int {
    let size: UInt64 = 1 << 32
    guard count > 0, count <= size else { throw ListeningError.randomness }
    let n = UInt64(count)
    for _ in 0..<32 {
        let word = UInt64(draw())
        if word < size - size % n { return Int(word % n) }
    }
    throw ListeningError.randomness
}

extension ListeningPair {
    /// Construct only from integer MIDI at A4 = 440 and check the exact rendered ratio.
    static func verified(_ a: Int, _ b: Int) throws -> (pair: Self, steps: Int) {
        let pair = try Self(Note(midi: a).frequency, Note(midi: b).frequency)
        let cents = try Pitch.cents(actual: pair.secondHz, target: pair.firstHz)
        guard abs(cents - Double((b - a) * 100)) < 1e-9 else { throw ListeningError.note }
        return (pair, b - a)
    }
}
