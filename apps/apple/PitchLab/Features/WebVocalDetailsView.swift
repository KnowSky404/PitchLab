import PitchLabCore
import SwiftUI

struct WebVocalDetailsView: View {
    let details: RestoredVocalDetails
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let tolerance = details.tolerance, let hold = details.holdMs {
                    Text("±\(tolerance) cents · \(Double(hold) / 1000, format: .number) s")
                        .pitchRow()
                }
                ForEach(details.trials.indices, id: \.self) { index in
                    Section {
                        response(details.trials[index])
                    } header: {
                        Text("Trial \(index + 1) of \(details.trials.count)")
                    }
                    .pitchRow()
                }
            }
            .privacySensitive()
            .pitchListPage()
            .navigationTitle(Text("Response details", tableName: "VocalFeedback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("web-vocal-done")
                }
            }
        }
    }

    @ViewBuilder
    private func response(_ trial: WebVocalInspection.Response) -> some View {
        switch trial.outcome {
        case .success: Label("Goal reached", systemImage: "checkmark.circle")
        case .failure: Label("Goal not reached", systemImage: "arrow.counterclockwise")
        case .unmeasurable: Label("Not enough reliable pitch to score", systemImage: "waveform.slash")
        }
        LabeledContent("Voiced time", value: trial.coverage, format: .percent.precision(.fractionLength(1)))
        LabeledContent { Text(trial.frames, format: .number) } label: {
            Text("Reliable frames", tableName: "VocalFeedback")
        }
        if let target = trial.targetHz {
            LabeledContent("Target frequency") {
                Text("\(target, format: .number.precision(.fractionLength(2))) Hz")
            }
            if trial.replayed { Text("Reference replayed") }
        } else if let start = trial.startHz {
            LabeledContent { Text("\(start, format: .number.precision(.fractionLength(2))) Hz") } label: {
                Text("Starting pitch", tableName: "VocalFeedback")
            }
        }
        if let points = trial.trace {
            if points.contains(where: { $0.frequencyHz != nil }) {
                MonitorTrace(points: points, target: trial.targetHz ?? trial.startHz, tolerance: details.tolerance ?? 0)
                Text("Five seconds of pitch relative to the reference. Gaps indicate missing readings.", tableName: "WebRestore")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
            } else {
                Text("No reliable pitch in this trace.", tableName: "WebRestore")
            }
        } else {
            Text("No pitch trace was saved for this trial.", tableName: "WebRestore")
        }
    }
}
