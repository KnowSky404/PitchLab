import Foundation

/// Web vocal v1 trial ordering. The adapter owns permission, playback, wall
/// clock and device cleanup. Begin only after the input route is ready.
public struct VocalRound: Sendable {
    public enum Feedback: Sendable { case guided, delayed, unassisted }
    public enum Targets: Sendable {
        case fixed(Double)
        case anchor(Double)
        case list([Double], low: Double, high: Double)
        case region(low: Double, high: Double)

        func draw(_ random: () -> Double) throws -> Double {
            let bounds = 65.0...1_000.0
            func unit() throws -> Double {
                let value = random()
                guard (0..<1).contains(value) else { throw Invalid.draw }
                return value
            }
            switch self {
            case .fixed(let hz), .anchor(let hz):
                guard bounds.contains(hz) else { throw Invalid.target }
                return hz
            case let .list(values, low, high):
                guard bounds.contains(low), bounds.contains(high), low <= high,
                      (1...32).contains(values.count), values.allSatisfy({ (low...high).contains($0) })
                else { throw Invalid.target }
                return values[Int(try unit() * Double(values.count))]
            case let .region(low, high):
                guard bounds.contains(low), bounds.contains(high), low <= high else { throw Invalid.target }
                return min(high, low * pow(high / low, try unit()))
            }
        }
    }

    public enum Exercise: Sendable {
        case control(VocalControl.Motion)
        case matching(Targets, VocalMatching.Tolerance, VocalMatching.Hold, Feedback)
    }

    public enum Result: Sendable, Equatable {
        case control(VocalControl.Metrics)
        case matching(targetHz: Double, replayed: Bool, metrics: VocalMatching.Metrics)
    }

    public enum Invalid: Error { case target, draw, frame }
    public enum Phase: Equatable, Sendable { case ready, reference, guarding, responding, finished, cancelled }

    /// Each hardware effect carries an opaque generation. Never present
    /// playback commands to the learner as intermediate feedback.
    public enum Effect: Equatable, Sendable {
        case play(UUID, hz: Double)
        case wait(UUID, milliseconds: Int)
        case listen(UUID)
        case close
    }

    public static let referenceMs = 820
    public static let guardMs = 350
    public let exercise: Exercise
    public private(set) var phase: Phase = .ready
    private var generation: UUID?
    private var target: Double?
    private var replayed = false
    private var observations: [VocalResponseTrace.Observation] = []
    private var trials: [Result] = []

    private var retained: [[VocalResponseTrace.Observation]]?

    public init(_ exercise: Exercise, retainDerivedTraces: Bool = false) {
        self.exercise = exercise
        retained = retainDerivedTraces ? [] : nil
    }

    /// Only expose scored responses together, once per round instance. A caller
    /// must separately authorize persistence after confirming foreground completion.
    public mutating func takeCompletedTraces() -> [[VocalResponseTrace.Observation]]? {
        guard phase == .finished else { return nil }
        defer { discardTraces() }
        return retained
    }

    /// Also handles foreground loss between scoring and completion confirmation.
    public mutating func discardTraces() {
        retained = nil
    }

    private var feedback: Feedback {
        if case let .matching(_, _, _, policy) = exercise { return policy }
        return .guided
    }

    public var trialCount: Int { feedback == .unassisted ? 3 : 1 }
    public var displayLive: Bool { phase == .responding && feedback == .guided }
    public var displayedTarget: Double? { displayLive ? target : nil }
    public var canReplay: Bool { displayLive && target != nil && !replayed }
    public var completed: [Result]? { phase == .finished ? trials : nil }

    public mutating func start(draw: () -> Double) throws -> Effect? {
        guard phase == .ready else { return nil }
        return try next(draw: draw)
    }

    private mutating func next(draw: () -> Double) throws -> Effect {
        let id = UUID()
        observations.removeAll(keepingCapacity: true)
        generation = id
        switch exercise {
        case .control:
            phase = .responding
            return .listen(id)
        case let .matching(source, _, _, _):
            do {
                let hz = try source.draw(draw)
                target = hz
                phase = .reference
                return .play(id, hz: hz)
            } catch {
                cancel()
                throw error
            }
        }
    }

    public mutating func playbackEnded(_ id: UUID, naturally: Bool) -> Effect? {
        guard phase == .reference, generation == id else { return nil }
        guard naturally else { return cancel() }
        phase = .guarding
        return .wait(id, milliseconds: Self.guardMs)
    }

    public mutating func guardElapsed(_ id: UUID) -> Effect? {
        guard phase == .guarding, generation == id else { return nil }
        phase = .responding
        return .listen(id)
    }

    public mutating func replay() -> Effect? {
        guard canReplay, let target else { return nil }
        let id = UUID()
        generation = id
        replayed = true
        observations.removeAll(keepingCapacity: true)
        phase = .reference
        return .play(id, hz: target)
    }

    /// Accept frame-end offsets relative to the current response only.
    /// The first frame at or beyond the deadline closes the window and
    /// never enters the score. Adapter errors must also close the device.
    public mutating func receive(_ id: UUID, elapsedMs: Double, hz: Double?,
                                 draw: () -> Double) throws -> Effect? {
        guard phase == .responding, generation == id else { return nil }
        let ms = elapsedMs.rounded(.toNearestOrAwayFromZero)
        guard elapsedMs.isFinite, elapsedMs >= 0, ms > (observations.last?.elapsedMs ?? -1) else {
            cancel()
            throw Invalid.frame
        }
        if ms < VocalResponseTrace.responseMs {
            guard observations.count < 126,
                  hz.map({ (PitchDetector.minHz...PitchDetector.maxHz).contains($0) }) ?? true else {
                cancel()
                throw Invalid.frame
            }
            observations.append(.init(elapsedMs: ms, frequencyHz: hz))
            return nil
        }
        do {
            let trace = try VocalResponseTrace(observations)
            switch exercise {
            case let .control(motion):
                trials.append(.control(try VocalControl.evaluate(trace, motion: motion)))
            case let .matching(_, tolerance, hold, _):
                guard let target else { throw Invalid.target }
                let metrics = try VocalMatching.evaluate(trace, targetHz: target, tolerance: tolerance, hold: hold)
                trials.append(.matching(targetHz: target, replayed: replayed, metrics: metrics))
            }
            retained?.append(observations)
            if trials.count < trialCount { return try next(draw: draw) }
            generation = nil
            observations.removeAll()
            phase = .finished
            return .close
        } catch {
            cancel()
            throw error
        }
    }

    @discardableResult
    public mutating func cancel() -> Effect? {
        discardTraces()
        guard phase != .finished, phase != .cancelled else { return nil }
        phase = .cancelled
        observations.removeAll()
        trials.removeAll()
        generation = nil
        target = nil
        return .close
    }
}
