import Foundation

/// In-memory practice. No running accuracy or hearing estimate.
public struct AdaptivePractice: Sendable {
    public enum Direction: Sendable { case higher, lower }
    public enum Stop: Sendable { case boundary, limit }
    public static let gaps = ComparisonRound.Difference.allCases.map(\.rawValue)
    public static let limit = 16

    public struct Position: Sendable {
        public private(set) var index = 3
        public private(set) var streak = false
        public private(set) var blocks = 0
        public private(set) var count = 0
        public private(set) var stop: Stop?
        public var gap: Int { gaps[index] }
        public var suggestion: Int? { stop == .limit ? gap : nil }

        public init() {}

        mutating func advance(hit: Bool) throws {
            guard stop == nil else { throw ListeningError.transition }
            let step = hit ? (streak ? -1 : 0) : 1
            if gaps.indices.contains(index + step) { index += step } else { blocks += 1 }
            streak = step == 0
            count += 1
            if blocks == 3 { stop = .boundary }
            else if count == limit { stop = .limit }
        }
    }

    public struct Feedback: Sendable {
        public let gap: Int
        public let direction: Direction
        public let hit, blocked: Bool
    }

    public private(set) var position = Position()
    public private(set) var feedback: Feedback?
    public private(set) var phase = ListeningPhase.playing
    public private(set) var pair: ListeningPair

    public init(draw: () -> UInt32 = { .random(in: .min ... .max) }) {
        pair = Self.stimulus(gap: position.gap, draw: draw)
    }

    private static func stimulus(gap: Int, draw: () -> UInt32) -> ListeningPair {
        let rising = draw() < 0x8000_0000
        let u = Double(draw()) / 4_294_967_296
        let ratio = pow(2, Double(gap) / 1200)
        let low = 110 * pow(8 / ratio, u)
        let high = min(880, low * ratio)
        return rising ? ListeningPair(low, high) : ListeningPair(high, low)
    }

    public mutating func ended() throws {
        guard phase == .playing else { throw ListeningError.transition }
        phase = .ready
    }

    public mutating func answer(_ choice: Direction) throws {
        guard phase == .ready else { throw ListeningError.transition }
        let direction: Direction = pair.secondHz > pair.firstHz ? .higher : .lower
        let before = position
        try position.advance(hit: choice == direction)
        feedback = Feedback(gap: before.gap, direction: direction, hit: choice == direction,
                            blocked: position.blocks > before.blocks)
        phase = position.stop == nil ? .next : .done
    }

    public mutating func next(draw: () -> UInt32 = { .random(in: .min ... .max) }) throws {
        guard phase == .next else { throw ListeningError.transition }
        pair = Self.stimulus(gap: position.gap, draw: draw)
        feedback = nil
        phase = .playing
    }
}
