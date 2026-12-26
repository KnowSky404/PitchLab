import Foundation
import PitchLabCore

/// Evidence from a completed round, or from its fully verified local pitch windows.
/// Never derive a direction verdict from success, or qualification time from duration.
struct VocalIndicators: Codable, Equatable {
    struct Reading: Codable, Equatable {
        let directionCorrect: Bool?
        let initialCents: Double?
        let qualifiedMs: Double?

        init(_ result: VocalRound.Result) {
            switch result {
            case let .control(score):
                directionCorrect = score.directionCorrect
                initialCents = nil
                qualifiedMs = nil
            case let .matching(_, _, score):
                directionCorrect = nil
                initialCents = score.outcome == .unmeasurable ? nil : score.initialCents
                qualifiedMs = score.outcome == .unmeasurable ? nil : score.qualifiedMs
            }
        }

        var hasValue: Bool { directionCorrect != nil || initialCents != nil || qualifiedMs != nil }

        func fits(_ trial: VocalSummary.Trial, in summary: VocalSummary) -> Bool {
            if trial.outcome == .unmeasurable { return !hasValue }
            if summary.mode == .control {
                guard let directionCorrect, initialCents == nil, qualifiedMs == nil,
                      let motion = summary.motion.flatMap(VocalControl.Motion.init(rawValue:)) else { return false }
                return trial.fits(motion, observedDirection: directionCorrect)
            }
            guard directionCorrect == nil, let target = trial.targetHz, let hold = summary.holdMs,
                  let tolerance = summary.tolerance, let longest = trial.longestMs,
                  longest.rounded() == longest, longest < 240 || initialCents != nil,
                  (initialCents == nil) == (trial.finalCents == nil),
                  (qualifiedMs != nil) == (trial.outcome == .success) else { return false }
            if let initialCents {
                let low = 1200 * log2(PitchDetector.minHz / target) - 1e-8
                let high = 1200 * log2(PitchDetector.maxHz / target) + 1e-8
                guard initialCents >= low, initialCents <= high,
                      let final = trial.finalCents, final >= low, final <= high else { return false }
            }
            if let qualifiedMs {
                // The first qualifying window cannot start after the start of
                // the longest qualifying span. Both must fit in this response.
                let start = qualifiedMs - Double(hold)
                guard qualifiedMs.rounded() == qualifiedMs, start >= 0,
                      start + longest <= VocalResponseTrace.responseMs,
                      let initialCents, let final = trial.finalCents else { return false }
                let limit = Double(tolerance) + 1e-8
                // At onset the first stable window must be in the qualifying span.
                if start == 0, abs(initialCents) > limit { return false }
                // At the opposite boundary there is no room left for a later
                // stable window outside the qualifying span.
                if start + longest == VocalResponseTrace.responseMs, abs(final) > limit { return false }
                if longest == (trial.coverage * VocalResponseTrace.responseMs).rounded() {
                    // Every voiced sample belongs to this single stable span.
                    guard start == 0, abs(final) <= limit,
                          abs(initialCents - final) <= 45 + 1e-12,
                          let mae = trial.meanAbsoluteCents, mae <= limit + 1e-8,
                          let sd = trial.sdCents, sd <= min(22.5, limit) + 1e-8 else { return false }
                }
            }
            return true
        }
    }

    let version: Int
    let readings: [Reading]

    init(_ results: [VocalRound.Result]) {
        version = 1
        readings = results.map(Reading.init)
    }

    func fits(_ summary: VocalSummary) -> Bool {
        version == 1 && readings.count == summary.trials.count &&
            readings.contains(where: \.hasValue) &&
            zip(readings, summary.trials).allSatisfy { $0.fits($1, in: summary) }
    }
}
