import Foundation
import PitchLabCore

/// Only the final scoring windows. No voice samples, device identity or setup.
struct VocalTraceEvidence: Codable, Equatable {
    struct Point: Codable, Equatable {
        let ms: Double
        let hz: Double?

        var observation: VocalResponseTrace.Observation {
            .init(elapsedMs: ms, frequencyHz: hz)
        }
    }

    let version: Int
    let windows: [[Point]]

    init(_ traces: [[VocalResponseTrace.Observation]]) {
        version = 1
        windows = traces.map { trial in
            trial.map { Point(ms: $0.elapsedMs, hz: $0.frequencyHz) }
        }
    }

    func verifiedResults(for summary: VocalSummary) -> [VocalRound.Result]? {
        var results: [VocalRound.Result] = []
        guard version == 1, windows.count == summary.trials.count else { return nil }
        for (points, trial) in zip(windows, summary.trials) {
            guard points.count <= 126, points.allSatisfy({ $0.ms.rounded() == $0.ms }),
                  let trace = try? VocalResponseTrace(points.map(\.observation)) else { return nil }
            let result: VocalRound.Result
            if summary.mode == .control {
                guard let motion = summary.motion.flatMap(VocalControl.Motion.init(rawValue:)),
                      let score = try? VocalControl.evaluate(trace, motion: motion) else { return nil }
                result = .control(score)
            } else {
                guard let hz = trial.targetHz,
                      let band = summary.tolerance.flatMap(VocalMatching.Tolerance.init(rawValue:)),
                      let hold = summary.holdMs.flatMap(VocalMatching.Hold.init(rawValue:)),
                      let score = try? VocalMatching.evaluate(trace, targetHz: hz, tolerance: band, hold: hold)
                else { return nil }
                result = .matching(targetHz: hz, replayed: trial.replayed, metrics: score)
            }
            guard trial == VocalSummary.project(result) else { return nil }
            results.append(result)
        }
        return results
    }

    func fits(_ summary: VocalSummary) -> Bool {
        verifiedResults(for: summary) != nil
    }
}
