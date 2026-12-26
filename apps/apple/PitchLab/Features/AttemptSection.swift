import SwiftUI

struct AttemptSection: View {
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var scene
    @Binding var list: AttemptList?
    @State private var review: Review?
    @State private var confirming = false

    private struct Review {
        let id = UUID()
        let row: DirectionAttempt
    }

    var body: some View {
        Section {
            if let list {
                Text("Last saved progress only. Checkpoints do not count toward scores and cannot be resumed. Saved places are separate.", tableName: "Attempts")
                    .foregroundStyle(Color.pitchMuted)
                    .pitchRow()
                ForEach(list.rows) { row in
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 6) {
                            status(row.status).font(.headline)
                            if list.conflicts.contains(row.id) {
                                Text("Score conflict. Deleting this checkpoint leaves all scores unchanged.", tableName: "Attempts")
                                    .foregroundStyle(Color.pitchNegative)
                            }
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
                guard scene == .active, review?.id == item.id, list?.rows.contains(item.row) == true else { return }
                review = nil
                do {
                    try history.attempts.replace(item.row, with: nil)
                    list = try history.unfinishedPractice()
                } catch { list = nil }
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
