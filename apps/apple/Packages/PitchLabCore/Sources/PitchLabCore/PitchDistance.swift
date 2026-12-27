public enum WiderPair: Int, CaseIterable, Sendable {
    case first, second
    public var firstCents: Int { self == .first ? 700 : 300 }
    public var secondCents: Int { self == .second ? 700 : 300 }
}

public typealias PitchDistance = GapPractice<WiderPair>

extension GapPractice where Choice == WiderPair {
    public static var protocolID: String { "relative-distance" }
    static var starts: [Int] { [60, 63, 67, 70] }

    public init(draw: () -> UInt32 = { .random(in: .min ... .max) }) throws {
        try self.init(choices: WiderPair.allCases, draw: draw) { wider in
            let a = try Self.starts[sampleIndex(4, draw)]
            let b = try Self.starts[sampleIndex(4, draw)]
            return try Self.prompt(a, b, wider: wider)
        }
    }

    static func prompt(_ a: Int, _ b: Int, wider: WiderPair) throws -> Prompt {
        func make(_ start: Int, wide: Bool) throws -> (pair: ListeningPair, steps: Int) {
            guard let i = starts.firstIndex(of: start) else { throw ListeningError.note }
            let end = wide ? [67, 70, 60, 63][i] : [63, 60, 70, 67][i]
            return try ListeningPair.verified(start, end)
        }
        let first = try make(a, wide: wider == .first)
        let second = try make(b, wide: wider == .second)
        let gaps = [abs(first.steps), abs(second.steps)]
        guard gaps.sorted() == [3, 7] else { throw ListeningError.note }
        return Prompt(pairs: [first.pair, second.pair], target: gaps[0] > gaps[1] ? .first : .second)
    }
}
