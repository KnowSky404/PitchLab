public enum RisingInterval: Int, CaseIterable, Sendable {
    case minorThird = 3, perfectFourth = 5, perfectFifth = 7

    public enum Options: CaseIterable, Sendable {
        case two, three
        public var intervals: [RisingInterval] {
            self == .two ? [.minorThird, .perfectFifth] : RisingInterval.allCases
        }
    }
}

public typealias IntervalPractice = GapPractice<RisingInterval>

extension GapPractice where Choice == RisingInterval {
    public static var protocolID: String { "interval-identification" }

    public init(options: RisingInterval.Options = .two, draw: () -> UInt32 = { .random(in: .min ... .max) }) throws {
        try self.init(choices: options.intervals, draw: draw) { interval in
            try Self.prompt(48 + sampleIndex(24, draw), interval: interval)
        }
    }

    static func prompt(_ start: Int, interval: RisingInterval) throws -> Prompt {
        guard (48...71).contains(start) else { throw ListeningError.note }
        let (pair, steps) = try ListeningPair.verified(start, start + interval.rawValue)
        guard let target = RisingInterval(rawValue: steps) else { throw ListeningError.note }
        return Prompt(pairs: [pair], target: target)
    }
}
