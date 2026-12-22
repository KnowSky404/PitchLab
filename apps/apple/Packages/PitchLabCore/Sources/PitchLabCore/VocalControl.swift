import Foundation

/// The Web vocal-control v1 measurement rules for completed synthetic traces.
/// Callers own capture and session lifecycle; this evaluator does not record.
public enum VocalControl {
    public enum Motion: String, CaseIterable, Sendable {
        case up, down, arch, dip, steady
    }

    public enum Outcome: String, Sendable {
        case success, failure, unmeasurable
    }

    public struct Metrics: Sendable, Equatable {
        public let frames: Int
        public let validMs, coverage: Double
        public let sdCents, startHz, changeCents, turnCents, consistency: Double?
        public let directionCorrect: Bool?
        public let outcome: Outcome
    }

    /// A clipped sample contributes only its overlap to each 500 ms bin.
    /// The fixed bounds below match the current public Web v1 rules.
    public static func evaluate(_ trace: VocalResponseTrace, motion: Motion) throws -> Metrics {
        typealias Sample = VocalResponseTrace.Sample
        let samples = try trace.samples(relativeTo: Pitch.tuningHz)
        let validMs = Sample.sum(samples)
        let coverage = validMs / VocalResponseTrace.responseMs
        let deviation = Sample.deviation(samples, validMs: validMs)
        let binWidth = VocalResponseTrace.responseMs / 10
        let bins = (0..<10).map { i -> Double? in
            let lower = Double(i) * binWidth
            let upper = lower + binWidth
            let clipped = samples.compactMap { sample -> Sample? in
                let weight = min(sample.at + sample.weight, upper) - max(sample.at, lower)
                return weight > 0 ? Sample(at: sample.at, weight: weight, cents: sample.cents) : nil
            }
            return Sample.sum(clipped) >= 150 ? Sample.median(clipped) : nil
        }
        let start = bins[0] ?? bins[1]
        let end = bins[9] ?? bins[8]
        let middle = bins[4...5].compactMap { $0 }
        let turn = motion == .arch || motion == .dip
        let pivot = middle.isEmpty ? nil : middle.reduce(0, +) / Double(middle.count)
        let first = motion == .up || motion == .arch ? 1.0 : -1.0

        let pairs = (1..<10).compactMap { i -> Bool? in
            guard let current = bins[i], let previous = bins[i - 1], !(turn && i == 5) else { return nil }
            let change = current - previous
            if motion == .steady { return abs(change) <= 35 }
            return change * first * (turn && i > 5 ? -1 : 1) >= -10
        }
        let consistency = pairs.isEmpty ? nil : Double(pairs.filter { $0 }.count) / Double(pairs.count)
        let change = start.flatMap { from in end.map { $0 - from } }
        let turnCents = turn ? start.flatMap { from in pivot.map { $0 - from } } : nil
        let startHz = try start.map { try Pitch.transpose(Pitch.tuningHz, byCents: $0) }

        let directionCorrect: Bool?
        if coverage >= VocalResponseTrace.minCoverage, let start, let end, pairs.count >= 4,
           !turn || pivot != nil {
            switch motion {
            case .steady:
                directionCorrect = (deviation ?? .infinity) <= 35
            case .arch, .dip:
                directionCorrect = pivot.map { min(($0 - start) * first, ($0 - end) * first) >= 80 }
            case .up, .down:
                directionCorrect = (end - start) * first >= 80
            }
        } else {
            directionCorrect = nil
        }
        let outcome: Outcome = directionCorrect.map { $0 && (consistency ?? 0) >= 0.65 ? .success : .failure }
            ?? .unmeasurable
        return Metrics(frames: samples.count, validMs: validMs, coverage: coverage,
                       sdCents: deviation, startHz: startHz, changeCents: change, turnCents: turnCents,
                       consistency: consistency, directionCorrect: directionCorrect, outcome: outcome)
    }
}
