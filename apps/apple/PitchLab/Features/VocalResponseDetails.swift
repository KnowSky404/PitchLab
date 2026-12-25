import PitchLabCore
import SwiftUI

/// Computed values for the current, completed round. Saved summaries have no such attachment.
struct VocalResponseDetails: View {
    let result: VocalRound.Result
    let number: Int

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                switch result {
                case let .control(score):
                    frames(score.frames)
                    metric("Starting pitch", score.startHz, unit: .hz)
                case let .matching(_, _, score):
                    frames(score.frames)
                    metric("Initial error", score.initialCents, unit: .cents)
                    metric("In tune during voiced time", score.inTuneFraction, unit: .fraction)
                    metric("Time to hold", score.qualifiedMs, unit: .milliseconds)
                    metric("Error reduction", score.reductionCents, unit: .cents)
                    Text("Time to hold starts at the first reliable pitch. Negative reduction means the final error was larger.",
                         tableName: "VocalFeedback")
                        .font(.footnote)
                        .foregroundStyle(Color.pitchMuted)
                }
                Text("These details are only shown here and are not saved with the summary.",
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
        let display = abs(value) < 0.05 ? 0.0 : value
        return display.formatted(.number.locale(locale).precision(.fractionLength(1))
            .sign(strategy: .always(includingZero: false)))
    }

    @Environment(\.locale) private var locale
    private enum Unit { case hz, cents, milliseconds, fraction }

    private func metric(_ title: LocalizedStringKey, _ value: Double?, unit: Unit) -> some View {
        LabeledContent {
            if let value {
                switch unit {
                case .hz:
                    Text("\(value, format: .number.precision(.fractionLength(2))) Hz")
                case .cents:
                    Text("\(Self.signedCents(value, locale: locale)) cents")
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
