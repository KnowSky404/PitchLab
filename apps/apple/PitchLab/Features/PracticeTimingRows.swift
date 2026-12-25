import PitchLabCore
import SwiftUI

struct PracticeTimingRows: View {
    let timing: DirectionPracticeTiming

    var body: some View {
        LabeledContent("Average response time", value: timing.mean)
            .foregroundStyle(Color.pitchInk)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Average response time"))
            .accessibilityValue(Text(verbatim: timing.mean))
            .accessibilityIdentifier("practice-mean-time")
        LabeledContent("Median response time", value: timing.median)
            .foregroundStyle(Color.pitchInk)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Median response time"))
            .accessibilityValue(Text(verbatim: timing.median))
            .accessibilityIdentifier("practice-median-time")
    }
}

/// Match Web Math.round for nonnegative durations. Keep the original statistics unrounded.
struct DirectionPracticeTiming {
    let mean: String
    let median: String

    init?(mode: DirectionMode, result: DirectionRound.Result?) {
        guard mode == .practice, let result else { return nil }
        self.init(meanMs: result.meanMs, medianMs: result.medianMs)
    }

    /// Only validated full practice detail has ten observed times. Never infer
    /// missing observations from a score or use a partial round.
    init?(mode: DirectionMode, responses: [Double]) {
        guard mode == .practice, responses.count == mode.trialCount,
              responses.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let times = responses.sorted()
        let middle = times.count / 2
        self.init(meanMs: times.reduce(0, +) / Double(times.count),
                  medianMs: (times[middle - 1] + times[middle]) / 2)
    }

    private init?(meanMs: Double, medianMs: Double) {
        guard meanMs.isFinite, medianMs.isFinite else { return nil }
        let format = FloatingPointFormatStyle<Double>.number.grouping(.never).precision(.fractionLength(0))
        mean = meanMs.rounded().formatted(format) + " ms"
        median = medianMs.rounded().formatted(format) + " ms"
    }
}
