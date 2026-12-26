import SwiftUI

struct VocalAttemptSection: View {
    @Environment(VocalHistory.self) private var history
    @Environment(\.scenePhase) private var scene
    @Binding var rows: [VocalAttempt]?
    let filtered: [VocalAttempt]?
    @State private var review: Review?
    @State private var confirming = false

    private struct Review {
        let id = UUID()
        let row: VocalAttempt
    }

    var body: some View {
        Section {
            if let rows {
                Text("Last saved status only. These records have no scores and cannot be resumed.", tableName: "Attempts")
                    .foregroundStyle(Color.pitchMuted)
                    .pitchRow()
                ForEach(filtered ?? rows) { row in
                    VStack(alignment: .leading, spacing: 10) {
                        details(row)
                        if filtered == nil {
                            Button(role: .destructive) {
                                guard scene == .active else { return }
                                review = Review(row: row)
                                confirming = true
                            } label: {
                                Text("Delete checkpoint", tableName: "Attempts").frame(minHeight: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("vocal-attempt-delete")
                        }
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
            Text("Unfinished vocal exercises · This device", tableName: "Attempts")
        }
        .alert(Text("Delete this vocal checkpoint?", tableName: "Attempts"),
               isPresented: $confirming, presenting: review) { item in
            Button(role: .destructive) {
                guard filtered == nil, scene == .active, review?.id == item.id, rows?.contains(item.row) == true else { return }
                review = nil
                do {
                    try history.attempts.replace(item.row, with: nil)
                    rows = try history.attempts.load()
                } catch { rows = nil }
            } label: { Text("Delete checkpoint", tableName: "Attempts") }
            Button("Cancel", role: .cancel) {
                if review?.id == item.id { review = nil }
            }
        } message: { item in
            Text(Date(timeIntervalSince1970: Double(item.row.started)),
                 format: .dateTime.year().month().day().hour().minute().second())
        }
        .onChange(of: filtered != nil) { review = nil; confirming = false }
        .onDisappear { review = nil; confirming = false }
    }

    private func details(_ row: VocalAttempt) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                switch row.status {
                case .incomplete: Text("Incomplete round", tableName: "Attempts")
                case .invalid: Text("Invalid round", tableName: "RoundStatus")
                case .abandoned: Text("Abandoned round", tableName: "RoundStatus")
                }
            }.font(.headline)
            Text(Date(timeIntervalSince1970: Double(row.started)),
                 format: .dateTime.year().month().day().hour().minute().second())
            if history.visibleSummaries.contains(where: { $0.id == row.id }) {
                Text("Score conflict. Deleting this checkpoint leaves all scores unchanged.", tableName: "Attempts")
                    .foregroundStyle(Color.pitchNegative)
            }
            switch row.kind {
            case .control: Text("Pitch Control")
            case .guided: Text("Matching · Guided", tableName: "Attempts")
            case .delayed: Text("Matching · Delayed feedback", tableName: "Attempts")
            case .unassisted: Text("Matching · Unassisted assessment", tableName: "Attempts")
            }
            if row.status == .incomplete {
                Text("Only the start was saved. Final progress is unknown.", tableName: "Attempts")
            } else {
                Text("Finished responses: \(row.finished) / \(row.kind.planned)", tableName: "Attempts")
                Text("Elapsed: \(row.elapsed) s", tableName: "Attempts")
                switch row.stage {
                case .reference: Text("Stopped during reference playback", tableName: "Attempts")
                case .guarding: Text("Stopped before the response", tableName: "Attempts")
                case .responding: Text("Stopped during the response", tableName: "Attempts")
                case .opened, .unknown: EmptyView()
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("vocal-attempt-" + row.status.rawValue)
    }
}
