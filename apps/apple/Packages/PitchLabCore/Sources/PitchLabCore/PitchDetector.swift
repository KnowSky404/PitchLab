import Foundation

/// Default PitchLab YIN v1 measurement contract. PCM handling only: no audio I/O,
/// timestamp, smoothing, capture state or scoring.
public struct PitchDetector: Sendable {
    public static let version = 1
    public static let minHz = 60.0
    public static let maxHz = 1050.0
    public static let frameMilliseconds = 64
    public static let hopMilliseconds = 40
    public static let minRMS = 0.003
    public static let minConfidence = 0.87

    public enum InputError: Error, Equatable {
        case unsupportedSampleRate
        case wrongFrameLength
    }

    public struct Measurement: Equatable, Sendable {
        public let frequencyHz: Double?
        public let confidence: Double
        public let rms: Double
        public var isVoiced: Bool { frequencyHz != nil }
    }

    public let sampleRate: Double
    public let frameSampleCount: Int
    public let hopSampleCount: Int
    private let factor: Int
    private let decimatedRate: Double
    private let limit: Int
    private var samples: [Float]
    private var raw: [Double]
    private var difference: [Double]

    /// Limit supported capture formats and bound scratch allocation.
    public init(sampleRate: Double) throws {
        guard sampleRate.isFinite, (16_000...96_000).contains(sampleRate) else {
            throw InputError.unsupportedSampleRate
        }
        self.sampleRate = sampleRate
        frameSampleCount = Int((sampleRate * Double(Self.frameMilliseconds) / 1_000).rounded())
        hopSampleCount = Int((sampleRate * Double(Self.hopMilliseconds) / 1_000).rounded())
        factor = max(1, Int(sampleRate / 12_000))
        decimatedRate = sampleRate / Double(factor)
        limit = Int(ceil(decimatedRate / Self.minHz)) + 1
        samples = Array(repeating: 0, count: frameSampleCount / factor)
        raw = Array(repeating: 0, count: limit + 1)
        difference = Array(repeating: 0, count: limit + 1)
    }

    /// Analyze one complete mono Float32 frame. Reuse the detector for successive
    /// frames and make calls serially on the capture/analysis owner.
    public mutating func analyze(_ input: [Float]) throws -> Measurement {
        guard input.count == frameSampleCount else { throw InputError.wrongFrameLength }

        var energy = 0.0
        var peak = 0.0
        for i in samples.indices {
            var sum = 0.0
            for j in 0..<factor {
                let value = Double(input[i * factor + j])
                guard value.isFinite else { return Self.unvoiced(rms: 0) }
                peak = max(peak, abs(value))
                energy += value * value
                sum += value
            }
            samples[i] = Float(sum / Double(factor))
        }
        // The Web decimator truncates the final partial averaging bucket.
        // Reject malformed/clipped tail samples as well: interpolation uses them.
        for i in (samples.count * factor)..<input.count {
            let value = Double(input[i])
            guard value.isFinite else { return Self.unvoiced(rms: 0) }
            peak = max(peak, abs(value))
        }
        let rms = sqrt(energy / Double(samples.count * factor))
        let missing = Self.unvoiced(rms: rms)
        guard rms >= Self.minRMS, peak < 0.999 else { return missing }

        var total = 0.0
        difference[0] = 1
        let length = samples.count - limit
        for lag in 1...limit {
            var sum = 0.0
            for j in 0..<length {
                let delta = Double(samples[j]) - Double(samples[j + lag])
                sum += delta * delta
            }
            raw[lag] = sum
            total += sum
            difference[lag] = total == 0 ? 1 : (sum * Double(lag)) / total
        }

        var best = 0
        for i in 2..<limit {
            let value = difference[i]
            guard value <= 1 - Self.minConfidence,
                  value <= difference[i - 1], value < difference[i + 1] else { continue }
            if best == 0 {
                best = i
                continue
            }
            if i > best * 2 + 3 { break }
            if abs(i - 2 * best) <= 3 {
                if let full = period(i) {
                    let halfError = residual(input, lag: full / 2, rms: rms)
                    if halfError > 0.002, residual(input, lag: full, rms: rms) < halfError * 0.25 {
                        best = i
                    }
                }
                break
            }
        }
        guard best > 0, let lag = period(best) else { return missing }
        let frequency = decimatedRate / lag
        guard (Self.minHz...Self.maxHz).contains(frequency) else { return missing }
        // Do not accept a false subharmonic of a pitch above the supported range.
        if frequency * 2 > Self.maxHz, residual(input, lag: lag / 2, rms: rms) < 0.001 {
            return missing
        }
        return Measurement(frequencyHz: frequency, confidence: 1 - difference[best], rms: rms)
    }

    private static func unvoiced(rms: Double) -> Measurement {
        Measurement(frequencyHz: nil, confidence: 0, rms: rms)
    }

    private func period(_ index: Int) -> Double? {
        let a = raw[index - 1], b = raw[index], c = raw[index + 1]
        let result = Double(index) + (0.5 * (a - c)) / (a + c - 2 * b)
        return result.isFinite && result > 0 ? result : nil
    }

    /// Fractional-lag residual at the original sample rate separates dominant
    /// second harmonics from truly octave-higher signals.
    private func residual(_ input: [Float], lag: Double, rms: Double) -> Double {
        let offset = lag * Double(factor)
        guard offset >= 1, offset < Double(input.count - 2) else { return .infinity }
        let k = Int(offset), u = offset - Double(k)
        let length = input.count - k - 2
        var error = 0.0
        for j in stride(from: 0, to: length, by: factor) {
            let i = j + k
            let a = Double(input[i - 1]), b = Double(input[i])
            let c = Double(input[i + 1]), d = Double(input[i + 2])
            let interpolated = b + 0.5 * u * (c - a + u * (2 * a - 5 * b + 4 * c - d + u * (3 * (b - c) + d - a)))
            let delta = Double(input[j]) - interpolated
            error += delta * delta
        }
        return error / (2 * rms * rms * ceil(Double(length) / Double(factor)))
    }
}
