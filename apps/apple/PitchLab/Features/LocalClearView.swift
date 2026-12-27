import SwiftUI
import PitchLabCore

private extension ClearCategory {
    var label: LocalizedStringKey {
        switch self {
        case .direction(.scores, .practice, _): "Practice scores"
        case .direction(.scores, .assessment, _): "Assessment scores"
        case .direction(_, .practice, true): "Practice answers only"
        case .direction(_, .assessment, true): "Assessment answers only"
        case .direction(_, .practice, false): "Practice scores and attached details"
        case .direction(_, .assessment, false): "Assessment scores and attached details"
        case .web(_, .practice): "Pitch Direction · Practice"
        case .web(_, .assessment): "Pitch Direction · Assessment"
        case .web(_, .control), .vocal(.control), .restoredVocal(.control): "Pitch Control"
        case .web(_, .guided), .vocal(.guided), .restoredVocal(.guided): "Matching · Guided"
        case .web(_, .delayed), .vocal(.delayed), .restoredVocal(.delayed): "Matching · Delayed"
        case .web(_, .unassisted), .vocal(.unassisted), .restoredVocal(.unassisted): "Matching · Unassisted"
        }
    }

    var sourceLabel: LocalizedStringKey {
        switch self {
        case .direction(.device, _, _): "On-device Pitch Direction"
        case .direction(.scores, _, _): "Imported Apple scores · v1"
        case .direction(.files, _, _): "Restored Apple rounds · v2"
        case .web(.direction, _): "Restored Web · Direction-only archive"
        case .web(.sessions, _): "Restored Web · Mixed archive"
        case .vocal: "On-device vocal summaries"
        case .restoredVocal: "Restored Apple vocal summaries"
        }
    }

    var key: String {
        switch self {
        case .direction(let source, let mode, let details):
            "\(source.rawValue)-\(mode.rawValue)-\(details ? "answers" : "scores")"
        case .web(let source, let group): "web-\(source == .direction ? "direction" : "sessions")-\(group.rawValue)"
        case .vocal(let mode): "voice-\(mode.rawValue)"
        case .restoredVocal(let mode): "restored-voice-\(mode.rawValue)"
        }
    }
}

struct LocalClearView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var visible = false
    @State private var review: ClearReview?
    @State private var ticket = UUID()
    @State private var notice: LocalizedStringKey?

    private var title: Text { Text("Clear local training data", tableName: "LocalClear") }

    var body: some View {
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let current = ticket
        Form {
            if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.filesRecoveryRequired {
                message("Storage could not be verified. Changes may be partial. Stop and check History before retrying.")
            } else if history.fileScope == nil {
                Text("Requires local history with iCloud sync off and verified storage. Reopen the app if storage is unavailable.", tableName: "AppleBackupFiles").pitchRow()
            } else if let review {
                preview(review)
            } else {
                if let notice { message(notice) }
                Text("Choose one group of completed records to review. Filters in History do not apply.", tableName: "LocalClear").pitchRow()
                direction(.device, current)
                Section {
                    choice(.vocal(.control), current)
                    choice(.vocal(.guided), current)
                    choice(.vocal(.delayed), current)
                    choice(.vocal(.unassisted), current)
                } header: { Text("On-device vocal summaries", tableName: "LocalClear") }
                direction(.scores, current)
                direction(.files, current)
                if history.hasRestoredVocal {
                    Section {
                        choice(.restoredVocal(.control), current)
                        choice(.restoredVocal(.guided), current)
                        choice(.restoredVocal(.delayed), current)
                        choice(.restoredVocal(.unassisted), current)
                    } header: { Text("Restored Apple vocal summaries", tableName: "LocalClear") }
                }
                web(.direction, current)
                web(.sessions, current)
                exclusions
            }
        }
        .pitchListPage()
        .id(ticket)
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true }
        .onDisappear { visible = false; reset() }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onChange(of: history.fileScope) { if review != nil { reset() } }
        .onChange(of: history.restoreRevision) {
            if case .web = review?.scope.category { reset() }
        }
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text, tableName: "LocalClear").accessibilityIdentifier("clear-result").pitchRow()
    }

    private var exclusions: some View {
        Text("Keeps other groups and archives, unfinished sessions, settings, shared records, iCloud, pending sync and external copies. Remove single restored Web rounds in History.", tableName: "LocalClear")
            .font(.footnote).pitchRow()
    }

    private func direction(_ source: ClearCategory.Source, _ current: UUID) -> some View {
        Section {
            ForEach(DirectionMode.allCases, id: \.self) { mode in
                if source != .scores { choice(.direction(source, mode, detailsOnly: true), current) }
                choice(.direction(source, mode, detailsOnly: false), current)
            }
        } header: {
            Text(ClearCategory.direction(source, .practice, detailsOnly: false).sourceLabel, tableName: "LocalClear")
        }
    }

    @ViewBuilder private func web(_ source: WebRestoreArchive, _ current: UUID) -> some View {
        if !history.sessions(in: source).isEmpty {
            Section {
                ForEach(source.clearGroups, id: \.rawValue) { group in
                    choice(.web(source, group), current)
                }
            } header: {
                Text(ClearCategory.web(source, .practice).sourceLabel, tableName: "LocalClear")
            }
        }
    }

    private func choice(_ category: ClearCategory, _ current: UUID) -> some View {
        Button {
            guard visible, phase == .active, ticket == current, review == nil else { return }
            reset()
            do { review = try history.reviewClear(category, vocals: vocals) }
            catch { failed(error) }
        } label: {
            Text(category.label, tableName: "LocalClear")
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityIdentifier("clear-" + category.key).pitchRow()
    }

    private func count(_ label: LocalizedStringKey, _ value: Int, _ key: String) -> some View {
        LabeledContent { Text(verbatim: String(value)).monospacedDigit().accessibilityIdentifier("clear-count-" + key) }
        label: { Text(label, tableName: "LocalClear") }
    }

    @ViewBuilder private func preview(_ plan: ClearReview) -> some View {
        let scope = plan.scope
        Section {
            Text(scope.category.label, tableName: "LocalClear").font(.headline)
                .accessibilityIdentifier("clear-selection")
            if case .web = scope.category {
                count("Completed Web rounds to remove", scope.removedScores, "scores")
                count("Answer sets to remove", scope.answerSets, "answers")
                count("Trials with pitch traces", scope.traces, "traces")
            } else {
                count("Summaries to remove", scope.removedScores, "scores")
            }
            if case .direction = scope.category {
                count("Answer sets to remove", scope.answerSets, "answers")
                if scope.removedScores == 0 {
                    Text("Scores stay. Saved answers and playback conditions will be removed.", tableName: "LocalClear")
                }
            } else if case .vocal = scope.category {
                count("Summaries with derived traces", scope.traces, "traces")
                count("Summaries with additional indicators", scope.indicators, "indicators")
            }
            count("Trials to remove", scope.trials, "trials")
            if case .web = scope.category {
                count("Rounds with condition notes", scope.conditions, "conditions")
                Text("This removes entire rounds in this archive, including task settings, results, any capture details, notes and pitch traces.", tableName: "LocalClear")
            } else {
                count("Rounds with saved conditions or setup", scope.conditions, "conditions")
            }
        } header: { Text(scope.category.sourceLabel, tableName: "LocalClear") }
        .pitchRow().privacySensitive()
        exclusions
        if case .web = scope.category {
            Text("This cannot be undone here. Only the selected archive changes.", tableName: "LocalClear").pitchRow()
        } else {
            Text("This cannot be undone here. Interrupted multi-file removal may leave some changes in place.", tableName: "LocalClear").pitchRow()
        }
        Button(role: .destructive) {
            guard visible, phase == .active, review?.id == plan.id else { return }
            do {
                try plan.confirm(history: history, vocals: vocals)
                reset()
                notice = "Selected local data cleared."
            } catch { reset(); failed(error) }
        } label: {
            Label { Text("Permanently clear this group", tableName: "LocalClear") }
            icon: { Image(systemName: "trash") }
                .foregroundStyle(Color.pitchNegative)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("clear-confirm").pitchRow()
        Button("Cancel", role: .cancel) { if review?.id == plan.id { reset() } }
            .accessibilityIdentifier("clear-cancel").pitchRow()
    }

    private func reset() {
        review?.cancel()
        review = nil
        ticket = UUID()
        notice = nil
    }

    private func failed(_ error: Error) {
        switch error {
        case ClearIssue.empty: notice = "No matching records in this group."
        case ClearIssue.busy: notice = "Finish any active export and verify local storage first."
        case ClearIssue.protected: notice = "The group overlaps protected records or unverified details. No removal is available."
        case ClearIssue.recovery: notice = "Storage could not be verified. Changes may be partial. Stop and check History before retrying."
        case ManualError.tooLarge: notice = "This history exceeds the safe review limit."
        default: notice = "History changed or could not be verified. Check your records and review again."
        }
    }
}
