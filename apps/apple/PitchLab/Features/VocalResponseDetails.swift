import PitchLabCore
import SwiftUI

/// Full feedback stays in the completed round. Local history can show a limited subset.
struct VocalResponseDetails: View {
    let result: VocalRound.Result
    let number: Int

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                switch result {
                case let .control(score):
                    frames(score.frames)
                    DirectionReading(correct: score.directionCorrect)
                    metric("Starting pitch", score.startHz, unit: .hz)
                case let .matching(_, _, score):
                    frames(score.frames)
                    signedMetric("Initial error", score.initialCents, id: "initial")
                    metric("In tune during voiced time", score.inTuneFraction, unit: .fraction)
                    metric("Time to hold", score.qualifiedMs, unit: .milliseconds)
                    signedMetric("Error reduction", score.reductionCents, id: "reduction")
                    Text("Time to hold starts at the first reliable pitch. Negative reduction means the final error was larger.",
                         tableName: "VocalFeedback")
                        .font(.footnote)
                        .foregroundStyle(Color.pitchMuted)
                }
                Text("Only scored responses can contribute to saved indicators.",
                     tableName: "VocalFeedback")
                    .font(.footnote)
                    .foregroundStyle(Color.pitchMuted)
            }
            .padding(.vertical, 6)
        } label: {
            Text("Response details", tableName: "VocalFeedback")
                .frame(minHeight: 44)
        }
        .tint(Color.pitch)
        .accessibilityIdentifier("response-details-\(number)")
        .privacySensitive()
    }

    private func frames(_ count: Int) -> some View {
        LabeledContent {
            Text(count, format: .number)
        } label: {
            Text("Reliable frames", tableName: "VocalFeedback")
        }
    }

    // Match Web signed() at one decimal place. Do not alter the stored score.
    nonisolated static func signedCents(_ value: Double, locale: Locale) -> String {
        // Web toFixed chooses the nearest tenth of the actual binary value,
        // breaking exact ties away from zero. Compare with one fused operation
        // so that 0.15 (just below its midpoint) does not become a tie.
        let lower = (abs(value) * 10).rounded(.down)
        let midpointDifference = (-(lower + 0.5)).addingProduct(abs(value), 10)
        let tenths = midpointDifference < 0 ? lower : lower + 1
        let display = (value < 0 && tenths != 0 ? -tenths : tenths) / 10
        return display.formatted(.number.locale(locale).precision(.fractionLength(1))
            .sign(strategy: .always(includingZero: false)))
    }

    @Environment(\.locale) private var locale

    private func signedMetric(_ title: LocalizedStringKey, _ value: Double?, id: String) -> some View {
        let name = Text(title, tableName: "VocalFeedback")
        let reading = value.map { Text("\(Self.signedCents($0, locale: locale)) cents") }
            ?? Text("Unavailable", tableName: "VocalFeedback")
        return LabeledContent { reading } label: { name }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(name)
            .accessibilityValue(reading)
            .accessibilityIdentifier("response-\(id)-\(number)")
    }

    private enum Unit { case hz, milliseconds, fraction }

    private func metric(_ title: LocalizedStringKey, _ value: Double?, unit: Unit) -> some View {
        LabeledContent {
            if let value {
                switch unit {
                case .hz:
                    Text("\(value, format: .number.precision(.fractionLength(2))) Hz")
                case .milliseconds:
                    Text("\(value, format: .number.precision(.fractionLength(0))) ms", tableName: "VocalFeedback")
                case .fraction:
                    Text(value, format: .percent.precision(.fractionLength(1)))
                }
            } else {
                Text("Unavailable", tableName: "VocalFeedback")
                    .foregroundStyle(Color.pitchMuted)
            }
        } label: {
            Text(title, tableName: "VocalFeedback")
        }
    }
}

struct DirectionReading: View {
    let correct: Bool?

    var body: some View {
        LabeledContent {
            if let correct {
                Text(correct ? "Correct" : "Incorrect", tableName: "VocalFeedback")
            } else {
                Text("Unavailable", tableName: "VocalFeedback")
            }
        } label: {
            Text("Direction or steady correct", tableName: "VocalFeedback")
        }
    }
}

struct SavedIndicators: View {
    let reading: VocalIndicators.Reading
    let control: Bool
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Local indicators", tableName: "VocalFeedback").font(.subheadline.bold())
            if control {
                DirectionReading(correct: reading.directionCorrect)
            } else {
                LabeledContent {
                    if let initial = reading.initialCents {
                        Text("\(VocalResponseDetails.signedCents(initial, locale: locale)) cents")
                    } else {
                        Text("Unavailable", tableName: "VocalFeedback")
                    }
                } label: { Text("Initial error", tableName: "VocalFeedback") }
                LabeledContent {
                    if let time = reading.qualifiedMs {
                        Text("\(time, format: .number.precision(.fractionLength(0))) ms", tableName: "VocalFeedback")
                    } else {
                        Text("Unavailable", tableName: "VocalFeedback")
                    }
                } label: { Text("Time to hold", tableName: "VocalFeedback") }
                Text("Timed from the first reliable pitch.", tableName: "VocalFeedback")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
            }
        }
        .privacySensitive()
    }
}
