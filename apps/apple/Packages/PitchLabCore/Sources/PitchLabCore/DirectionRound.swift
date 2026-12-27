import Foundation

public enum DirectionMode: String, CaseIterable, Sendable {
    case practice, assessment

    public var trialCount: Int { self == .practice ? 10 : 20 }
}

public enum DirectionAnswer: String, CaseIterable, Sendable {
    case higher, lower
}

/// One in-memory Pitch Direction v1 session. The caller supplies monotonic milliseconds.
public struct DirectionRound: Sendable {
    public enum Phase: Sendable {
        case ready, playing, waiting, answered, completed, interrupted, ended
    }

    /// Current in-memory status only. Only a completed round exposes a result.
    public enum Status: Sendable {
        case incomplete, completed, abandoned, invalid
    }

    public enum GenerationError: Error {
        case invalidLevel, invalidRange, invalidDraw
    }

    public struct Pair: Equatable, Sendable {
        public let firstHz: Double
        public let secondHz: Double
        public let signedCents: Int
        public var direction: DirectionAnswer { secondHz > firstHz ? .higher : .lower }
    }

    public struct Feedback: Equatable, Sendable {
        public let response: DirectionAnswer
        public let direction: DirectionAnswer
        public let signedCents: Int
        public let responseTimeMs: Double
        public let replayCount: Int
        public var correct: Bool { response == direction }
    }

    public struct PracticeTrial: Equatable, Identifiable, Sendable {
        public let id: Int
        public let pair: Pair
        public let feedback: Feedback
    }

    public struct Result: Equatable, Sendable {
        public let correct: Int
        public let answered: Int
        public let omissions: Int
        public let accuracy: Double
        public let meanMs: Double
        public let medianMs: Double
    }

    public static let levels = [1200, 700, 400, 200, 100, 50, 25, 10]
    public let mode: DirectionMode
    public let level: Int
    public let minHz: Double
    public let maxHz: Double
    public private(set) var phase = Phase.ready
    public private(set) var replayCount = 0
    public private(set) var status = Status.incomplete
    public private(set) var attempted = 0

    private let pairs: [Pair]
    private var responses: [Feedback] = []
    private var interruptedPlayback = false
    private var activeToken: UUID?
    private var waitingSince: Double?

    public var trialCount: Int { pairs.count }
    public var answered: Int { responses.count }
    public var omissions: Int { trialCount - answered }
    // A heard pair is valid while awaiting an answer. An interrupted or
    // abandoned unanswered pair is invalid. Replaying does not add a trial.
    public var validPairs: Int { answered + (phase == .waiting ? 1 : 0) }
    public var invalidPairs: Int { attempted - validPairs }
    public private(set) var index = 1
    public var current: Pair { pairs[index - 1] }
    public var canPlay: Bool {
        phase == .ready || (mode == .practice && (phase == .waiting || phase == .interrupted))
    }

    public var feedback: Feedback? {
        guard mode == .practice, phase == .answered || phase == .completed else { return nil }
        return responses.last
    }

    // Only successful playback followed by a valid answer enters the denominator.
    // Keep partial statistics private to the module, even after an assessment stops.
    var statistics: Result? {
        guard !responses.isEmpty else { return nil }
        let correct = responses.filter(\.correct).count
        let times = responses.map(\.responseTimeMs).sorted()
        let middle = (times[(answered - 1) / 2] + times[answered / 2]) / 2
        return Result(
            correct: correct, answered: answered, omissions: omissions,
            accuracy: Double(correct) / Double(answered),
            meanMs: times.reduce(0, +) / Double(answered), medianMs: middle
        )
    }

    /// Count each retried pair once, including retries after interrupted playback.
    public var retriedPairCount: Int? {
        guard mode == .practice, phase == .completed else { return nil }
        return responses.count { $0.replayCount > 0 }
    }

    public var result: Result? { phase == .completed ? statistics : nil }

    /// Only the active, naturally completed practice round has full detail.
    /// Assessments, partial rounds, and persisted summaries never project trials.
    public var completedPracticeTrials: [PracticeTrial]? {
        guard mode == .practice, phase == .completed, responses.count == pairs.count else { return nil }
        return orderedTrials
    }

    /// Separate from live feedback. An interrupted practice can still finish
    /// and show its score, but it cannot produce a persistent answer record.
    public var completedAnswerTrials: [PracticeTrial]? {
        guard !interruptedPlayback, phase == .completed, status == .completed,
              responses.count == mode.trialCount else { return nil }
        return orderedTrials
    }

    private var orderedTrials: [PracticeTrial] {
        zip(pairs, responses).enumerated().map { offset, values in
            PracticeTrial(id: offset + 1, pair: values.0, feedback: values.1)
        }
    }

    public init(mode: DirectionMode, level: Int, minHz: Double = 110, maxHz: Double = 880) throws {
        try self.init(mode: mode, level: level, minHz: minHz, maxHz: maxHz) {
            Double.random(in: 0..<1)
        }
    }

    /// Inject draws in 0..<1 for deterministic tests. Use system randomness in live rounds.
    public init(
        mode: DirectionMode, level: Int, minHz: Double = 110, maxHz: Double = 880,
        random: () -> Double
    ) throws {
        guard Self.levels.contains(level) else { throw GenerationError.invalidLevel }
        let ratio = exp2(Double(level) / 1200)
        let low = minHz * ratio
        let high = maxHz / ratio
        guard minHz.isNormal, minHz > 0, maxHz.isFinite, low < high, (high / low).isFinite else {
            throw GenerationError.invalidRange
        }
        self.mode = mode
        self.level = level
        self.minHz = minHz
        self.maxHz = maxHz

        func draw() throws -> Double {
            let value = random()
            guard (0..<1).contains(value) else { throw GenerationError.invalidDraw }
            return value
        }

        let count = mode.trialCount
        var intervals = (0..<count).map { $0 < count / 2 ? level : -level }
        for i in (1..<count).reversed() {
            let j = Int(try draw() * Double(i + 1))
            intervals.swapAt(i, j)
        }

        // A single log-uniform reference distribution for both directions.
        pairs = try intervals.map { cents in
            let first = low * pow(high / low, try draw())
            let second = try Pitch.transpose(first, byCents: Double(cents))
            return Pair(firstHz: first, secondHz: min(maxHz, max(minHz, second)), signedCents: cents)
        }
    }

    /// A fresh token identifies each attempt, including replays and restarted rounds.
    public mutating func play() -> UUID? {
        guard canPlay else { return nil }
        if phase != .ready { replayCount += 1 }
        let token = UUID()
        attempted = index
        activeToken = token
        waitingSince = nil
        phase = .playing
        return token
    }

    public mutating func finish(token: UUID, success: Bool, now: Double) {
        guard phase == .playing, activeToken == token else { return }
        guard success, now.isFinite, now >= 0 else {
            interrupt()
            return
        }
        activeToken = nil
        waitingSince = now
        phase = .waiting
    }

    public mutating func answer(_ response: DirectionAnswer, now: Double) {
        guard phase == .waiting, let start = waitingSince, now.isFinite, now >= start else { return }
        responses.append(Feedback(
            response: response, direction: current.direction, signedCents: current.signedCents,
            responseTimeMs: now - start, replayCount: replayCount
        ))
        waitingSince = nil
        phase = answered == trialCount ? .completed : .answered
        if phase == .completed { status = .completed }
    }

    public mutating func next() {
        guard phase == .answered else { return }
        index += 1
        replayCount = 0
        phase = .ready
    }

    public mutating func interrupt(leavingForeground: Bool = false) {
        guard phase == .playing || phase == .waiting else { return }
        activeToken = nil
        waitingSince = nil
        interruptedPlayback = true
        phase = .interrupted
        if mode == .assessment { status = leavingForeground ? .abandoned : .invalid }
    }

    public mutating func end(cancellingPlayback: Bool = false) {
        guard phase != .completed, phase != .ended else { return }
        if status == .incomplete {
            status = cancellingPlayback && phase == .playing ? .invalid : .abandoned
        }
        activeToken = nil
        waitingSince = nil
        phase = .ended
    }
}
