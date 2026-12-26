import SwiftUI

struct AttemptSection: View {
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var scene
    @Binding var rows: [DirectionAttempt]?
    @State private var review: Review?
    @State private var confirming = false

    private struct Review {
        let id = UUID()
        let row: DirectionAttempt
    }

    var body: some View {
        Section {
            if let rows {
                Text("Last saved progress only. These rounds have no score and cannot be resumed. Saved places are separate.", tableName: "Attempts")
                    .foregroundStyle(Color.pitchMuted)
                    .pitchRow()
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            status(row.status).font(.headline)
                            Text(Date(timeIntervalSince1970: Double(row.started)),
                                 format: .dateTime.year().month().day().hour().minute().second())
                            Text("Elapsed: \(row.elapsed) s", tableName: "Attempts")
                            HStack {
                                Text(row.mode == .practice ? "Practice" : "Assessment")
                                Text(verbatim: "· \(row.level)")
                                Text("cents")
                            }
                            LabeledContent("Answers submitted", value: String(row.answered))
                            LabeledContent("Unanswered", value: String(row.omissions))
                            Text("Valid pairs: \(row.valid) · Invalid pairs: \(row.invalid)", tableName: "RoundStatus")
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("attempt-" + row.status.rawValue)
                        Button(role: .destructive) {
                            guard scene == .active else { return }
                            review = Review(row: row)
                            confirming = true
                        } label: {
                            Text("Delete checkpoint", tableName: "Attempts").frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("attempt-delete")
                    }
                    .padding(.vertical, 4)
                    .pitchRow()
                }
            } else {
                Text("Couldn’t verify unfinished rounds. Reopen History to check again.", tableName: "Attempts")
                    .foregroundStyle(Color.pitchNegative)
                    .pitchRow()
            }
        } header: {
            Text("Unfinished Pitch Direction · This device", tableName: "Attempts")
        }
        .alert(Text("Delete this checkpoint?", tableName: "Attempts"), isPresented: $confirming, presenting: review) { item in
            Button(role: .destructive) {
                guard scene == .active, review?.id == item.id, rows?.contains(item.row) == true else { return }
                review = nil
                do {
                    try history.attempts.replace(item.row, with: nil)
                    rows = try history.unfinishedPractice()
                } catch { rows = nil }
            } label: { Text("Delete checkpoint", tableName: "Attempts") }
            Button("Cancel", role: .cancel) {
                if review?.id == item.id { review = nil }
            }
        } message: { item in
            Text(Date(timeIntervalSince1970: Double(item.row.started)), format: .dateTime.year().month().day().hour().minute().second())
        }
        .onDisappear { review = nil; confirming = false }
    }

    private func status(_ value: DirectionAttempt.Status) -> Text {
        switch value {
        case .incomplete: Text("Incomplete round", tableName: "Attempts")
        case .invalid: Text("Invalid round", tableName: "RoundStatus")
        case .abandoned: Text("Abandoned round", tableName: "RoundStatus")
        }
    }
}
