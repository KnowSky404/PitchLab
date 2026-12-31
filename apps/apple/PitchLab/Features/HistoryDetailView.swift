import PitchLabCore
import SwiftUI

/// Keep only the identity in navigation. Account-scoped content disappears as
/// soon as the store revokes visibility, even while this screen is open.
struct HistoryDetailView: View {
    enum Source {
        case native(UUID)
        case imported(UUID)
        case shared(String)
        case restored(String)
    }

    let source: Source
    @Environment(HistoryStore.self) private var history
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var phase
    @State private var showingConditions = false

    private var trialRecord: ExchangeRow? {
        switch source {
        case .shared(let id): return history.sharedHistory.first { $0.id == id }
        case .restored(let id):
            guard history.webRestoreToken != nil else { return nil }
            return history.restoredWeb.first { $0.id == id }
        case .native, .imported: return nil
        }
    }

    private var isImported: Bool {
        if case .imported = source { return true }
        return false
    }

    var body: some View {
        let topTabs = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let title = Text("Round details")
        List {
            if topTabs {
                title.font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("history-detail-heading")
                    .pitchRow()
            }
            switch source {
            case .native(let id), .imported(let id):
                let imported = isImported && phase == .active ? history.checkedFileRow(id) : nil
                if let entry = isImported ? imported?.score : history.entries.first(where: { $0.id == id }) {
                    let details = isImported ? imported?.answers?.trials :
                        (phase == .active ? history.deviceAnswers(entry) : nil)
                    summary(mode: entry.mode, level: entry.level, completedAt: entry.completedAt,
                            correct: entry.correct, total: entry.total,
                            provenance: details == nil ? "Apple · Summary only" : "Apple · This device")
                    if let trials = details {
                        if let timing = DirectionPracticeTiming(mode: entry.mode, responses: trials.map(\.elapsedMs)) {
                            PracticeTimingRows(timing: timing).pitchRow()
                        }
                        Section("Individual answers") {
                            ForEach(trials) { trial in
                                VStack(alignment: .leading, spacing: 6) {
                                    Label("Trial \(trial.id)", systemImage: trial.correct ? "checkmark.circle" : "xmark.circle")
                                    Text(trial.correct ? "Correct" : "Incorrect")
                                    Text("Your answer: \(answer(trial.response.direction))")
                                    Text("Expected answer: \(answer(trial.direction))")
                                    LabeledContent("Frequency pair (Hz)") {
                                        Text(verbatim: "\(number(trial.firstHz, places: 2)) → \(number(trial.secondHz, places: 2))")
                                    }
                                    LabeledContent("Signed interval (cents)") {
                                        Text(trial.cents, format: .number.sign(strategy: .always()))
                                    }
                                    LabeledContent("Response time (ms)") {
                                        Text(verbatim: number(trial.elapsedMs.rounded(), places: 0))
                                    }
                                    LabeledContent("Replays") {
                                        Text(trial.replays, format: .number)
                                    }
                                }
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("history-detail-local-trial-\(trial.id)")
                                .pitchRow()
                            }
                        }
                    } else {
                        summaryOnly
                    }
                } else {
                    unavailable
                }
            case .shared, .restored:
                if let row = trialRecord {
                    summary(mode: row.mode, level: row.level, completedAt: row.completedAt,
                            correct: row.correct, total: row.total,
                            provenance: row.isWeb ? "Web · Full trials" : "Apple · Summary only")
                    if row.isWeb, let web = try? WebDirection(row.source) {
                        if let timing = DirectionPracticeTiming(mode: web.mode, responses: web.detailTrials.map(\.responseTimeMs)) {
                            PracticeTimingRows(timing: timing).pitchRow()
                        }
                        conditions(web.detailConditions)
                        if case .restored(let id) = source, phase == .active,
                           let token = history.webRestoreToken, history.restoredWeb.count >= 2 {
                            let scope = RestoredAccuracy.Scope(id: id, token: token, revision: history.restoreRevision)
                            RestoredAccuracy(scope: scope, level: row.level).id(scope).pitchRow()
                        }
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
                                    LabeledContent("Frequency pair (Hz)") {
                                        Text(verbatim: "\(number(trial.firstHz, places: 2)) → \(number(trial.secondHz, places: 2))")
                                    }
                                    LabeledContent("Signed interval (cents)") {
                                        Text(trial.signedCents, format: .number.sign(strategy: .always()))
                                    }
                                    LabeledContent("Response time (ms)") {
                                        Text(verbatim: number(trial.responseTimeMs.rounded(), places: 0))
                                    }
                                    LabeledContent("Replays") {
                                        Text(trial.replayCount, format: .number)
                                    }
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
        .pitchNavigationTitle("Round details", visible: !topTabs)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func summary(mode: DirectionMode, level: Int, completedAt: Date,
                         correct: Int, total: Int, provenance: LocalizedStringKey) -> some View {
        Section {
            if isImported { Text("Imported Apple file", tableName: "FilesBackup").pitchRow() }
            else { Text(provenance).pitchRow() }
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

    private func conditions(_ info: WebDirection.DetailConditions) -> some View {
        Section {
            Button {
                showingConditions.toggle()
            } label: {
                HStack {
                    Text("Training conditions")
                    Spacer()
                    Image(systemName: showingConditions ? "chevron.up" : "chevron.down")
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .accessibilityValue(showingConditions ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("history-detail-conditions")
            .pitchRow()
            if showingConditions {
                LabeledContent("Protocol") {
                    Text(verbatim: "pitch-direction v1")
                }
                .accessibilityIdentifier("history-detail-web-protocol")
                .pitchRow()
                LabeledContent("Frequency range (Hz)") {
                    Text(verbatim: "\(number(info.minHz, places: 2))–\(number(info.maxHz, places: 2))")
                }.pitchRow()
                LabeledContent("Training volume") {
                    Text(Double(info.volumePercent) / 100, format: .percent)
                }.pitchRow()
                LabeledContent("Signal gain") {
                    Text(verbatim: number(info.gain, places: 4))
                }.pitchRow()
                Text("A4 = 440 Hz · Sine tones 400 ms · Gap 200 ms").pitchRow()
                Text(info.allowsReplay ? "Replay allowed · Immediate feedback"
                                       : "One listen · Feedback after the round").pitchRow()
            }
        }
    }

    private func number(_ value: Double, places: Int) -> String {
        value.formatted(.number.precision(.fractionLength(places)).locale(locale))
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

private struct RestoredAccuracy: View {
    struct Scope: Hashable {
        let id: String
        let token, revision: UUID
    }

    let scope: Scope
    let level: Int
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @State private var expanded = false
    @State private var points: [WebDirection.Accuracy]?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading) {
            DisclosureGroup(isExpanded: $expanded) {
                if let points {
                    if points.isEmpty {
                        Text("Two restored Web rounds with the same settings are needed.", tableName: "WebRestore")
                    } else {
                        Text("Up to five recent Web rounds by start time, oldest first. Earlier selections may be outside this list. Protocol, volume and gain match. Devices and rooms may differ.", tableName: "WebRestore")
                            .font(.footnote).foregroundStyle(Color.pitchMuted)
                        ForEach(points) { point in
                            let accuracy = Double(point.correct) / Double(point.total)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(point.startedAt, format: .dateTime.year().month().day().hour().minute().second())
                                    .font(.footnote).foregroundStyle(Color.pitchMuted)
                                Text("\(accuracy, format: .percent) · \(point.correct) of \(point.total) correct",
                                     tableName: "DirectionPractice")
                                    .monospacedDigit()
                                ProgressView(value: accuracy).accessibilityHidden(true)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("restored-direction-point")
                        }
                    }
                } else if failed {
                    Text("Couldn’t verify the local sessions. Reopen History.", tableName: "WebRestore")
                } else {
                    ProgressView()
                }
            } label: {
                Text("Recent accuracy · \(level) cents", tableName: "DirectionPractice")
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("restored-direction-accuracy")
            }
        }
        .privacySensitive()
        .task(id: expanded) {
            guard !Task.isCancelled else { return }
            points = nil
            failed = false
            guard expanded else { return }
            do {
                let rows = try verifiedRows()
                let result = try await WebDirection.TrendReader().read(rows, selected: scope.id)
                guard try verifiedRows() == rows else { throw ManualError.conflict }
                points = result
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .onDisappear { points = nil; expanded = false }
    }

    private func verifiedRows() throws -> [ExchangeRow] {
        try Task.checkCancellation()
        guard expanded, phase == .active, history.webRestoreToken == scope.token,
              history.restoreRevision == scope.revision else { throw ManualError.conflict }
        let rows = history.restoredWeb
        _ = try history.checkRestore(rows.map(WebSession.direction), token: scope.token, vocals: vocals)
        return rows
    }
}
