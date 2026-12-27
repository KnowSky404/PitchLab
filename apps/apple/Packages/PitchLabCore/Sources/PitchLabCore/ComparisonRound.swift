import Foundation

/// The fixed v1 comparisons have their own stimuli, block sizes and answer keys.
public struct ComparisonRound: Sendable {
    public enum Mode: Sendable { case practice, assessment }
    public enum Difference: Int, CaseIterable, Sendable { case ten = 10, quarter = 25, half = 50, one = 100, two = 200, four = 400 }
    public enum Exercise: Sendable, Hashable {
        case pitch(Difference), gain
        public var protocolID: String { self == .gain ? "digital-gain-order" : "pitch-direction-roving" }
        public var protocolVersion: Int { 1 }
    }
    /// First option means higher second for pitch, larger first for gain.
    public enum Choice: Int, CaseIterable, Sendable { case first, second }
    public enum Order: CaseIterable, Sendable { case equal, rise, fall }
    public enum Phase: Sendable { case playing, answer, next, done }
    public enum Invalid: Error { case volume, randomness, transition }
    public enum Example: CaseIterable, Sendable {
        case gain, fifth, octave
        public var pair: Pair {
            switch self {
            case .gain: Pair(440, 440, 0.08, 0.16)
            case .fifth: Pair(220, 220 * pow(2, 700.0 / 1200), 0.12, 0.12)
            case .octave: Pair(220, 440, 0.12, 0.12)
            }
        }
    }

    public struct Pair: Sendable, Equatable {
        public let firstHz, secondHz, firstPeak, secondPeak: Double

        init(_ a: Double, _ b: Double, _ x: Double, _ y: Double) {
            firstHz = a
            secondHz = b
            firstPeak = x
            secondPeak = y
        }

        var order: Order { firstPeak == secondPeak ? .equal : firstPeak < secondPeak ? .rise : .fall }
        func key(for exercise: Exercise) -> Choice {
            let first = exercise == .gain ? firstPeak > secondPeak : firstHz < secondHz
            return first ? .first : .second
        }
    }

    public struct Response: Sendable {
        public let number: Int
        public let pair: Pair
        public let choice, key: Choice
        public let ms: Double
        public let replays: Int
        public var correct: Bool { choice == key }
    }

    public let exercise: Exercise
    public let mode: Mode
    public let volume: Int
    let pairs: [Pair]
    private var answers: [Response] = []
    private var lastMs = 0.0
    public private(set) var phase = Phase.playing
    public private(set) var replays = 0
    public var count: Int { pairs.count }
    public var answered: Int { answers.count }
    public var playingPair: Pair? { phase == .playing ? pairs[answered] : nil }
    public var canReplay: Bool { phase == .answer && mode == .practice && replays < 32 }
    public var feedback: Response? { mode == .practice && (phase == .next || phase == .done) ? answers.last : nil }
    public var completed: [Response]? { phase == .done ? answers : nil }

    public init(exercise: Exercise, mode: Mode, volume: Int,
                draw: () -> UInt32 = { UInt32.random(in: .min ... .max) }) throws {
        guard (1...100).contains(volume) else { throw Invalid.volume }
        self.exercise = exercise
        self.mode = mode
        self.volume = volume
        let grid = UInt64(UInt32.max) + 1
        var block = [Pair]()
        let low = 0.08, high = 0.16
        for _ in 0..<(mode == .practice ? 1 : 2) {
            switch exercise {
            case .gain:
                for _ in 0..<6 {
                    block.append(Pair(440, 440, low, high))
                    block.append(Pair(440, 440, high, low))
                }
            case .pitch(let difference):
                let ratio = pow(2, Double(difference.rawValue) / 1200)
                for rising in [false, true] {
                    for (x, y) in [(low, low), (high, high), (low, high), (high, low), (low, high), (high, low)] {
                        let a = 110 * pow(8 / ratio, Double(draw()) / Double(grid))
                        let b = min(880, a * ratio)
                        block.append(rising ? Pair(a, b, x, y) : Pair(b, a, x, y))
                    }
                }
            }
        }
        // Rejection sampling keeps the Fisher–Yates permutation unbiased.
        func index(_ n: UInt64) throws -> Int {
            let limit = grid - grid % n
            for _ in 0..<32 {
                let x = UInt64(draw())
                if x < limit { return Int(x % n) }
            }
            throw Invalid.randomness
        }
        for i in stride(from: block.count - 1, through: 1, by: -1) {
            block.swapAt(i, try index(UInt64(i + 1)))
        }
        pairs = block
    }

    public mutating func ended(at ms: Double) throws {
        guard phase == .playing, ms.isFinite, ms >= lastMs else { throw Invalid.transition }
        lastMs = ms
        phase = .answer
    }

    public mutating func more() throws {
        guard phase == .next || canReplay else { throw Invalid.transition }
        replays = phase == .next ? 0 : replays + 1
        phase = .playing
    }

    public mutating func answer(_ choice: Choice, at ms: Double) throws {
        guard phase == .answer, ms.isFinite, ms >= lastMs else { throw Invalid.transition }
        let pair = pairs[answered]
        answers.append(Response(number: answered + 1, pair: pair, choice: choice, key: pair.key(for: exercise),
                                ms: ms - lastMs, replays: replays))
        lastMs = ms
        phase = answered == count ? .done : .next
    }
}

extension ComparisonRound {
    public enum Group: Sendable, Equatable {
        case total, truth(Choice), unequal, aligned, opposed, gain(Order, Choice?)
    }

    /// Descriptive 95% Wilson limits with each row's own denominator.
    public struct Statistic: Sendable {
        public let group: Group
        public let correct, count: Int
        public let accuracy, low, high: Double

        fileprivate init(_ group: Group, _ rows: [Response]) {
            self.group = group
            correct = rows.filter(\.correct).count
            count = rows.count
            let estimate = WilsonEstimate(nonempty: count, correct: correct)
            accuracy = estimate.accuracy
            low = estimate.low
            high = estimate.high
        }
    }

    public var report: [Statistic]? {
        guard let rows = completed else { return nil }
        return Self.statistics(rows, exercise: exercise)
    }

    static func statistics(_ rows: [Response], exercise: Exercise) -> [Statistic] {
        var result = [Statistic(.total, rows)]
        for key in Choice.allCases {
            result.append(Statistic(.truth(key), rows.filter { $0.key == key }))
        }
        guard exercise != .gain else { return result }
        let unequal = rows.filter { $0.pair.order != .equal }
        result.append(Statistic(.unequal, unequal))
        for same in [true, false] {
            result.append(Statistic(same ? .aligned : .opposed, unequal.filter {
                (($0.pair.order == .rise) == ($0.key == .first)) == same
            }))
        }
        for order in Order.allCases {
            let cell = rows.filter { $0.pair.order == order }
            result.append(Statistic(.gain(order, nil), cell))
            for key in Choice.allCases {
                result.append(Statistic(.gain(order, key), cell.filter { $0.key == key }))
            }
        }
        return result
    }
}

/// Descriptive 95% limits. The caller defines which observations belong together.
public struct WilsonEstimate: Sendable, Equatable {
    public let accuracy, low, high: Double

    public init?(correct: Int, count: Int) {
        guard count > 0, count <= 9_007_199_254_740_991, (0...count).contains(correct) else { return nil }
        self.init(nonempty: count, correct: correct)
    }

    fileprivate init(nonempty count: Int, correct: Int) {
        let n = Double(count), p = Double(correct) / n, z = 1.96
        let divisor = 1 + z * z / n
        let center = (p + z * z / (2 * n)) / divisor
        let radius = z * sqrt((p * (1 - p) + z * z / (4 * n)) / n) / divisor
        accuracy = p
        low = correct == 0 ? 0 : max(0, center - radius)
        high = correct == count ? 1 : min(1, center + radius)
    }
}
