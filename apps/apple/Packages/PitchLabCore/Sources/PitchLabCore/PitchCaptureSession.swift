import Foundation

/// Foreground capture contract for a future hardware adapter. No permission
/// prompts, microphone I/O, callbacks or persistence live in this value.
public struct PitchCaptureSession: Sendable {
    public struct Token: Equatable, Sendable {
        fileprivate let id: UUID
    }

    public enum Phase: Equatable, Sendable {
        case idle
        case awaitingPermission
        case ready
        case monitoring
        case denied
        case interrupted
    }

    public struct Reading: Equatable, Sendable {
        /// Elapsed time at window end, relative to the first accepted PCM sample.
        public let elapsedMilliseconds: Double
        public let measurement: PitchDetector.Measurement
    }

    public enum InputError: Error, Equatable {
        case oversizedChunk
    }

    public static let maxChunkSamples = 4096

    public private(set) var phase: Phase = .idle
    private var activeToken: Token?
    private var isForeground = false
    private var assembler: FrameAssembler?

    public init() {}

    /// Scene state must be observed before start. Going inactive always
    /// invalidates active/pending tokens; becoming active never restarts capture.
    public mutating func setForeground(_ foreground: Bool) {
        isForeground = foreground
        if !foreground { stop() }
    }

    /// Invoke only in response to a foreground user gesture.
    public mutating func requestStart() -> Token? {
        guard isForeground else { return nil }
        switch phase {
        case .idle, .denied, .interrupted: break
        case .awaitingPermission, .ready, .monitoring: return nil
        }
        let token = Token(id: UUID())
        activeToken = token
        phase = .awaitingPermission
        return token
    }

    /// Only a still-current permission completion can enable adapter startup.
    @discardableResult
    public mutating func resolvePermission(_ token: Token, granted: Bool) -> Bool {
        guard isCurrent(token, .awaitingPermission) else { return false }
        phase = granted ? .ready : .denied
        return granted
    }

    /// Confirm the actual route format, once. A format error fails closed.
    @discardableResult
    public mutating func begin(_ token: Token, sampleRate: Double) throws -> Bool {
        guard isCurrent(token, .ready) else { return false }
        do {
            assembler = FrameAssembler(detector: try PitchDetector(sampleRate: sampleRate))
            phase = .monitoring
            return true
        } catch {
            interrupt(token)
            throw error
        }
    }

    /// Discard old/late callbacks and bound each admitted work item. Input must
    /// be contiguous PCM from the agreed route; never bridge a source gap.
    public mutating func accept(_ input: [Float], token: Token) throws -> [Reading] {
        guard isCurrent(token, .monitoring) else { return [] }
        guard input.count <= Self.maxChunkSamples else {
            interrupt(token)
            throw InputError.oversizedChunk
        }
        return try assembler?.accept(input) ?? []
    }

    public mutating func stop() {
        assembler = nil
        activeToken = nil
        phase = .idle
    }

    /// Call on route loss/change, audio-session interruption, source failure or
    /// any dropped/noncontiguous chunk. No implicit resume.
    public mutating func interrupt(_ token: Token) {
        guard isForeground, token == activeToken,
              phase == .awaitingPermission || phase == .ready || phase == .monitoring else { return }
        assembler = nil
        activeToken = nil
        phase = .interrupted
    }

    private func isCurrent(_ token: Token, _ expected: Phase) -> Bool {
        isForeground && token == activeToken && phase == expected
    }

    private struct FrameAssembler: Sendable {
        private var detector: PitchDetector
        private var window: [Float]
        private var nextWrite = 0
        private var untilFrame: Int
        private var elapsedSamples: Double = 0

        init(detector: PitchDetector) {
            self.detector = detector
            window = [Float](repeating: 0, count: detector.frameSampleCount)
            untilFrame = window.count
        }

        mutating func accept(_ input: [Float]) throws -> [Reading] {
            var output: [Reading] = []
            for value in input {
                window[nextWrite] = value
                nextWrite += 1
                if nextWrite == window.count { nextWrite = 0 }
                elapsedSamples += 1
                untilFrame -= 1
                if untilFrame != 0 { continue }
                var contiguous = Array(window[nextWrite...])
                contiguous.append(contentsOf: window[..<nextWrite])
                let measurement = try detector.analyze(contiguous)
                output.append(Reading(
                    elapsedMilliseconds: elapsedSamples * 1000 / detector.sampleRate,
                    measurement: measurement
                ))
                untilFrame = detector.hopSampleCount
            }
            return output
        }
    }
}
