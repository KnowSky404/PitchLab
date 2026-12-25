import Foundation

/// Boundary between a foreground input adapter and Monitor's
/// ephemeral presentation state. Consume all events on one serial owner.
public struct PitchMonitor: Sendable {
    public typealias Token = PitchCaptureSession.Token

    /// Commands for an input source. Stopping a pending source must be safe;
    /// any later callback will be ignored.
    public enum Command: Equatable, Sendable {
        case requestPermission(Token)
        case startSource(Token)
        case stopSource(Token)
    }

    public enum SourceEvent: Sendable {
        case permission(Token, granted: Bool)
        case started(Token, sampleRate: Double)
        case samples(Token, [Float])
        case interrupted(Token)
    }

    public struct Display: Equatable, Sendable {
        public let frequencyHz: Double
        public let note: Note
        public let nearestErrorCents: Double
        public let targetErrorCents: Double?
        public let confidence: Double
    }

    public struct Point: Equatable, Sendable {
        public let elapsedMilliseconds: Double
        /// Nil marks a gap; it is never rendered or summarized as zero Hz.
        public let frequencyHz: Double?
    }

    /// The sole result crossing from PCM analysis to presentation. Deliberately
    /// excludes session, measurement internals, frame window and detector scratch.
    public struct Snapshot: Equatable, Sendable {
        fileprivate let token: Token?
        public let phase: PitchCaptureSession.Phase
        public let trace: [Point]
        public let current: Display?
        public let targetHz: Double?
        public let comfortableAnchorCandidateHz: Double?
    }

    public var snapshot: Snapshot {
        Snapshot(token: token, phase: phase, trace: trace, current: current, targetHz: targetHz,
                 comfortableAnchorCandidateHz: comfortableAnchorCandidateHz)
    }

    /// The foreground controller holds the permission grant only. A worker
    /// starts its own copy and exclusively owns the assembler. Reject results
    /// from an obsolete grant and apply the latest target, even mid-analysis.
    public func presentation(of reading: Snapshot) -> Snapshot? {
        guard phase == .ready, let token, reading.token == token, reading.phase == .monitoring else {
            return nil
        }
        let display = reading.current.map { value in
            Display(frequencyHz: value.frequencyHz, note: value.note,
                    nearestErrorCents: value.nearestErrorCents,
                    targetErrorCents: targetHz.flatMap { try? Pitch.cents(actual: value.frequencyHz, target: $0) },
                    confidence: value.confidence)
        }
        return Snapshot(token: token, phase: reading.phase, trace: reading.trace, current: display,
                        targetHz: targetHz, comfortableAnchorCandidateHz: reading.comfortableAnchorCandidateHz)
    }

    public private(set) var trace: [Point] = []
    public private(set) var current: Display?
    public private(set) var targetHz: Double?
    private var session = PitchCaptureSession()
    private var token: Token?
    private var latest: PitchDetector.Measurement?

    public var phase: PitchCaptureSession.Phase { session.phase }

    public init() {}

    /// Optional target is independent of the nearest-note label.
    @discardableResult
    public mutating func setTarget(hz: Double?) -> Bool {
        guard hz.map({ (65...1000).contains($0) }) ?? true else { return false }
        targetHz = hz
        updateDisplay()
        return true
    }

    public mutating func setForeground(_ foreground: Bool) -> Command? {
        session.setForeground(foreground)
        return foreground ? nil : finish()
    }

    public mutating func requestStart() -> Command? {
        guard let newToken = session.requestStart() else { return nil }
        token = newToken
        return .requestPermission(newToken)
    }

    public mutating func stop() -> Command? {
        session.stop()
        return finish()
    }

    public mutating func receive(_ event: SourceEvent) -> Command? {
        switch event {
        case let .permission(eventToken, granted):
            guard eventToken == token, phase == .awaitingPermission else { return nil }
            if session.resolvePermission(eventToken, granted: granted) { return .startSource(eventToken) }
            // A denial never started the source, but invalidate all late events.
            token = nil
        case let .started(eventToken, sampleRate):
            guard eventToken == token else { return nil }
            do {
                try session.begin(eventToken, sampleRate: sampleRate)
            } catch {
                return finish()
            }
        case let .samples(eventToken, pcm):
            guard eventToken == token, phase == .monitoring else { return nil }
            do {
                for reading in try session.accept(pcm, token: eventToken) {
                    append(reading)
                }
            } catch {
                session.interrupt(eventToken)
                return finish()
            }
        case let .interrupted(eventToken):
            guard eventToken == token else { return nil }
            session.interrupt(eventToken)
            return finish()
        }
        return nil
    }

    /// Identical to the Web monitor criterion, not a voice classification.
    /// An eventual UI may persist this scalar only upon an explicit save action.
    public var comfortableAnchorCandidateHz: Double? {
        let values = trace.suffix(15).compactMap(\.frequencyHz).sorted()
        guard values.count >= 14, let low = values.first, let high = values.last,
              high / low <= pow(2.0, 45.0 / 1200),
              (65...1000).contains(values[7]) else { return nil }
        return (values[7] * 100).rounded() / 100
    }

    private mutating func finish() -> Command? {
        let previous = token
        token = nil
        latest = nil
        current = nil
        trace.removeAll(keepingCapacity: true)
        return previous.map(Command.stopSource)
    }

    private mutating func append(_ reading: PitchCaptureSession.Reading) {
        let time = reading.elapsedMilliseconds
        let cutoff = time - 5_000
        trace.removeAll { $0.elapsedMilliseconds < cutoff }
        // Independently cap delivery storage even if future hop timing changes.
        if trace.count == 128 { trace.removeFirst() }
        trace.append(Point(elapsedMilliseconds: time, frequencyHz: reading.measurement.frequencyHz))
        latest = reading.measurement
        updateDisplay()
    }

    private mutating func updateDisplay() {
        guard let latest, let frequency = latest.frequencyHz,
              let nearest = try? Pitch.nearest(frequency) else {
            current = nil
            return
        }
        current = Display(
            frequencyHz: frequency,
            note: nearest.note,
            nearestErrorCents: nearest.errorCents,
            targetErrorCents: targetHz.flatMap { try? Pitch.cents(actual: frequency, target: $0) },
            confidence: latest.confidence
        )
    }
}
