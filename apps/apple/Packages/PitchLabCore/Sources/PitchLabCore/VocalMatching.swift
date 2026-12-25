import Foundation

/// Completed-response scoring for Web vocal-matching v1. No capture, reference
/// playback, target selection, clock, session policy, persistence or UI.
public enum VocalMatching {
    public enum Tolerance: Int, CaseIterable, Sendable {
        case ten = 10, twentyFive = 25, fifty = 50, oneHundred = 100
    }

    public enum Hold: Int, CaseIterable, Sendable {
        case halfSecond = 500, oneSecond = 1_000, twoSeconds = 2_000
    }

    public enum Outcome: String, Sendable { case success, failure, unmeasurable }
    public enum Correction: String, Sendable { case up, down, steady }
    public enum ValidationError: Error, Equatable { case invalidTarget }

    public struct Metrics: Sendable, Equatable {
        public let frames: Int
        public let validMs, coverage: Double
        public let sdCents: Double?
        public let outcome: Outcome
        public let initialCents, finalCents, initialAbsCents, finalAbsCents: Double?
        public let maeCents, medianAbsCents, rmseCents, inTuneFraction: Double?
        public let longestMs: Double
        public let entryMs, qualifiedMs, reductionCents: Double?
        public let correction: Correction?
        public let corrected: Bool
    }

    public static func evaluate(
        _ trace: VocalResponseTrace, targetHz: Double, tolerance: Tolerance, hold: Hold
    ) throws -> Metrics {
        try score(trace, targetHz: targetHz, tolerance: tolerance, hold: hold, spreadLimit: 45.0 + 1e-12)
    }

    /// Read-only compatibility for validating Web v1 sessions without a spread-rule marker.
    /// Never use this stricter historical rule for new responses.
    public static func evaluateLegacyWebImport(
        _ trace: VocalResponseTrace, targetHz: Double, tolerance: Tolerance, hold: Hold
    ) throws -> Metrics {
        try score(trace, targetHz: targetHz, tolerance: tolerance, hold: hold, spreadLimit: 45)
    }

    private static func score(
        _ trace: VocalResponseTrace, targetHz: Double, tolerance: Tolerance, hold: Hold, spreadLimit: Double
    ) throws -> Metrics {
        guard (65...1_000).contains(targetHz) else { throw ValidationError.invalidTarget }
        typealias Sample = VocalResponseTrace.Sample
        let samples = try trace.samples(relativeTo: targetHz)
        let validMs = Sample.sum(samples)
        let coverage = validMs / VocalResponseTrace.responseMs
        let holdMs = Double(hold.rawValue)
        let stableMs = 240.0
        let toleranceLimit = Double(tolerance.rawValue) + 1e-8
        func inside(_ value: Double) -> Bool { abs(value) <= toleranceLimit }
        var initial: Double?
        var final: Double?
        var entryMs: Double?
        var qualifiedMs: Double?
        var longestMs = 0.0

        if let onset = samples.first?.at {
            for i in samples.indices {
                var low = Double.infinity
                var high = -Double.infinity
                var allInside = true
                if entryMs == nil, inside(samples[i].cents) { entryMs = samples[i].at - onset }
                for j in i..<samples.count {
                    let current = samples[j]
                    if j > i, current.at > samples[j - 1].at + samples[j - 1].weight + 1e-6 { break }
                    low = min(low, current.cents)
                    high = max(high, current.cents)
                    if high - low > spreadLimit { break }
                    allInside = allInside && inside(current.cents)
                    let length = current.at + current.weight - samples[i].at
                    if length >= stableMs, length - current.weight < stableMs {
                        let center = Sample.median(Array(samples[i...j]))
                        if initial == nil { initial = center }
                        final = center
                    }
                    if allInside {
                        longestMs = max(longestMs, length)
                        if length >= holdMs, qualifiedMs == nil {
                            qualifiedMs = samples[i].at - onset + holdMs
                        }
                    }
                }
            }
        }

        let outcome: Outcome = coverage < VocalResponseTrace.minCoverage ? .unmeasurable
            : qualifiedMs == nil ? .failure : .success
        let correction: Correction? = initial.flatMap { from in final.map { to in
            let delta = to - from
            return delta > 0 ? .up : delta < 0 ? .down : .steady
        } }
        let corrected = outcome == .success
            && (initial.map { !inside($0) } ?? false)
            && (final.map(inside) ?? false)
            && (qualifiedMs.map { $0 >= stableMs } ?? false)
        let absSamples = samples.map { Sample(at: $0.at, weight: $0.weight, cents: abs($0.cents)) }
        return Metrics(
            frames: samples.count, validMs: validMs, coverage: coverage,
            sdCents: Sample.deviation(samples, validMs: validMs), outcome: outcome,
            initialCents: initial, finalCents: final,
            initialAbsCents: initial.map(abs), finalAbsCents: final.map(abs),
            maeCents: validMs > 0 ? Sample.sum(samples, abs) / validMs : nil,
            medianAbsCents: Sample.median(absSamples),
            rmseCents: validMs > 0 ? sqrt(Sample.sum(samples) { $0 * $0 } / validMs) : nil,
            inTuneFraction: validMs > 0 ? Sample.sum(samples) { inside($0) ? 1 : 0 } / validMs : nil,
            longestMs: longestMs, entryMs: entryMs, qualifiedMs: qualifiedMs,
            reductionCents: initial.flatMap { from in final.map { abs(from) - abs($0) } },
            correction: correction, corrected: corrected
        )
    }
}
