import Foundation

/// An already observed, bounded response window. This model has no source,
/// audio permission, playback, storage or serialization behavior.
public struct VocalResponseTrace: Sendable {
    public enum ValidationError: Error, Equatable {
        case tooManyObservations, invalidTimestamp, invalidFrequency
    }

    public struct Observation: Sendable {
        public let elapsedMs: Double
        /// Nil is unvoiced or unreliable, not zero pitch.
        public let frequencyHz: Double?

        public init(elapsedMs: Double, frequencyHz: Double?) {
            self.elapsedMs = elapsedMs
            self.frequencyHz = frequencyHz
        }
    }

    public static let responseMs = 5_000.0
    static let gapMs = 60.0
    static let hopMs = 40.0
    public static let minCoverage = 0.4
    private let observations: [Observation]

    public init(_ observations: [Observation]) throws {
        guard observations.count <= 126 else { throw ValidationError.tooManyObservations }
        var previous = -1.0
        for point in observations {
            guard point.elapsedMs >= 0, point.elapsedMs < Self.responseMs,
                  point.elapsedMs > previous else { throw ValidationError.invalidTimestamp }
            if let hz = point.frequencyHz, !(PitchDetector.minHz...PitchDetector.maxHz).contains(hz) {
                throw ValidationError.invalidFrequency
            }
            previous = point.elapsedMs
        }
        self.observations = observations
    }

    struct Sample {
        let at, weight, cents: Double

        static func sum(_ samples: [Self], _ value: (Double) -> Double = { _ in 1 }) -> Double {
            samples.reduce(0) { $0 + $1.weight * value($1.cents) }
        }

        static func median(_ samples: [Self]) -> Double? {
            var half = sum(samples) / 2
            for sample in samples.sorted(by: { $0.cents < $1.cents }) {
                half -= sample.weight
                if half <= 0 { return sample.cents }
            }
            return nil
        }

        static func deviation(_ samples: [Self], validMs: Double) -> Double? {
            guard validMs > 0 else { return nil }
            let mean = sum(samples, { $0 }) / validMs
            return sqrt(sum(samples) { let delta = $0 - mean; return delta * delta } / validMs)
        }
    }

    func samples(relativeTo referenceHz: Double) throws -> [Sample] {
        try observations.indices.compactMap { i in
            let point = observations[i]
            guard let hz = point.frequencyHz else { return nil }
            let next = i + 1 < observations.count ? observations[i + 1].elapsedMs : Self.responseMs
            let duration = next - point.elapsedMs
            let weight = duration > Self.gapMs ? Self.hopMs : duration
            return Sample(at: point.elapsedMs, weight: weight,
                          cents: try Pitch.cents(actual: hz, target: referenceHz))
        }
    }
}
