import PitchLabCore
import SwiftUI

/// Keep only the identity in navigation. Account-scoped content disappears as
/// soon as the store revokes visibility, even while this screen is open.
struct HistoryDetailView: View {
    enum Source {
        case native(UUID)
        case shared(String)
    }

    let source: Source
    @Environment(HistoryStore.self) private var history

    var body: some View {
        List {
            switch source {
            case .native(let id):
                if let entry = history.entries.first(where: { $0.id == id }) {
                    summary(mode: entry.mode, level: entry.level, completedAt: entry.completedAt,
                            correct: entry.correct, total: entry.total, provenance: "Apple · Summary only")
                    summaryOnly
                } else {
                    unavailable
                }
            case .shared(let id):
                if let row = history.sharedHistory.first(where: { $0.id == id }) {
                    summary(mode: row.mode, level: row.level, completedAt: row.completedAt,
                            correct: row.correct, total: row.total,
                            provenance: row.isWeb ? "Web · Full trials" : "Apple · Summary only")
                    if row.isWeb, let web = try? WebDirection(row.source) {
                        Section("Individual answers") {
                            ForEach(web.detailTrials) { trial in
                                VStack(alignment: .leading, spacing: 6) {
                                    Label {
                                        Text("Trial \(trial.id)")
                                    } icon: {
                                        Image(systemName: trial.correct ? "checkmark.circle" : "xmark.circle")
                                    }
                                    Text(trial.correct ? "Correct" : "Incorrect")
                                    Text("Your answer: \(answer(trial.response))")
                                    Text("Expected answer: \(answer(trial.expected))")
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("history-detail-trial-\(trial.id)")
                                .pitchRow()
                            }
                        }
                    } else if row.isWeb {
                        unavailable
                    } else {
                        summaryOnly
                    }
                } else {
                    unavailable
                }
            }
        }
        .pitchListPage()
        .navigationTitle("Round details")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summary(mode: DirectionMode, level: Int, completedAt: Date,
                         correct: Int, total: Int, provenance: LocalizedStringKey) -> some View {
        Section {
            Text(provenance).pitchRow()
            LabeledContent {
                Text(mode == .practice ? "Practice" : "Assessment")
            } label: {
                Text("Mode")
            }.pitchRow()
            LabeledContent {
                Text("\(level) cents")
            } label: {
                Text("Pitch difference")
            }.pitchRow()
            LabeledContent {
                Text(completedAt, format: .dateTime.year().month().day().hour().minute())
            } label: {
                Text("Completed")
            }.pitchRow()
            LabeledContent {
                Text(verbatim: "\(correct) / \(total)")
            } label: {
                Text("Correct answers")
            }
            .accessibilityIdentifier("history-detail-score")
            .pitchRow()
        }
    }

    private func answer(_ value: DirectionAnswer) -> Text {
        Text(value == .higher ? "Higher" : "Lower")
    }

    private var summaryOnly: some View {
        Text("This Apple record contains a score summary, not individual answers.")
            .foregroundStyle(Color.pitchMuted)
            .accessibilityIdentifier("history-detail-summary-only")
            .pitchRow()
    }

    private var unavailable: some View {
        Text("This round is no longer available.")
            .foregroundStyle(Color.pitchMuted)
            .accessibilityIdentifier("history-detail-unavailable")
            .pitchRow()
    }
}
