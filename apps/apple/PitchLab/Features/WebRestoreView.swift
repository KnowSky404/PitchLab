import PitchLabCore
import SwiftUI
import UniformTypeIdentifiers

struct WebRestoreView: View {
    @Environment(VocalHistory.self) private var vocals
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var zone
    @State private var filters = RestoredFilters()
    @State private var exportIntent = WebExportIntent()
    @State private var details: RestoredVocalDetails?
    @State private var cannotOpen = false
    @State private var picking = false
    @State private var request: UUID?
    @State private var reading: Task<Void, Never>?
    @State private var traceConsent: UUID?
    @State private var review: WebRestoreReview?
    @State private var undo: WebRestoreRemoval?
    @State private var removal: WebRestoreRemoval?
    @State private var message: LocalizedStringKey?

    var body: some View {
        let topTabs = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let title = Text("Restore Web rounds", tableName: "WebRestore")
        let owner = exportIntent.scope
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.webRestoreToken != nil {
                if exportIntent.selection != nil {
                    WebSessionExport(intent: exportIntent)
                    Button("Cancel", role: .cancel) {
                        if exportIntent.scope == owner { exportIntent.reset() }
                    }
                        .accessibilityIdentifier("cancel-web-selection")
                        .pitchRow()
                    localRounds(history.restoredSessions.filter { exportIntent.selection?.visible?.contains($0.id) != false })
                } else if let review {
                    preview(review)
                } else if reading != nil {
                    ProgressView().pitchRow()
                    Button("Cancel", role: .cancel) { clear() }.pitchRow()
                } else {
                    if let message {
                        Text(message, tableName: "WebRestore").accessibilityIdentifier("restore-notice").pitchRow()
                    }
                    if let undo {
                        Button { removal = undo } label: {
                            Text("Undo this restore", tableName: "WebRestore")
                        }
                        .accessibilityIdentifier("restore-undo")
                        .pitchRow()
                    }
                    Section {
                        Text("Choose a Web backup or history export with completed Pitch Direction, Pitch Control or Vocal Pitch Matching sessions. Keep files with partial sessions on Web.", tableName: "WebRestore")
                        Text("Choose a local copy. A Files provider may download the selected document.", tableName: "WebInspection")
                        Button {
                            clear()
                            request = UUID()
                            picking = true
                        } label: {
                            Text("Choose Web file", tableName: "WebRestore")
                        }
                        .accessibilityIdentifier("restore-open")
                    }
                    .pitchRow()
                    if !history.restoredSessions.isEmpty {
                        browse(owner: owner)
                    }
                }
            } else if history.restoreError {
                Text("Restored Web rounds could not be verified. Keep your backup and reopen the app.", tableName: "WebRestore")
                    .pitchRow()
            } else {
                Text("Restoring requires healthy local storage and iCloud sync to be off. No Web backup will be applied.", tableName: "WebRestore")
                    .pitchRow()
            }
        }
        // A long disclosure can leave the result and undo button above the
        // viewport. Begin each new preview and its result at the first row.
        .id(review?.id)
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { selection in
            guard let ticket = request, let token = history.webRestoreToken, phase == .active, reading == nil else { return }
            guard case let .success(url) = selection else { clear(); return }
            prepare(url, ticket: ticket, token: token)
        }
        .alert(Text("Remove these local copies?", tableName: "WebRestore"), isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), presenting: removal) { plan in
            Button(role: .destructive) { remove(plan) } label: {
                Text("Remove local copies", tableName: "WebRestore")
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the selected restored rounds will be removed. Your backup and other records stay unchanged.", tableName: "WebRestore")
        }
        .sheet(item: $details) { item in
            if phase == .active, item.isCurrent(in: history) {
                WebVocalDetailsView(details: item)
            }
        }
        .alert(Text("Cannot verify this round. Check local history.", tableName: "WebRestore"),
               isPresented: $cannotOpen) { Button("OK", role: .cancel) {} }
        .onChange(of: history.restoreRevision) { details = nil; exportIntent.reset() }
        .onChange(of: phase) { if phase != .active { clear() } }
        .onChange(of: history.webRestoreToken) { filters = RestoredFilters(); clear() }
        .onDisappear { clear() }
    }

    private func fileTitle(_ format: WebFileInspection.Format) -> Text {
        switch format {
        case .backupV1: Text("Web v1 backup with settings", tableName: "WebInspection")
        case .backupV2: Text("Web v2 backup with settings", tableName: "WebInspection")
        case .historyV1: Text("Web v1 history export", tableName: "WebInspection")
        case .historyV2: Text("Web v2 history export", tableName: "WebInspection")
        }
    }

    private func preview(_ plan: WebRestoreReview) -> some View {
        Section {
            fileTitle(plan.source.inspection.format)
                .font(.headline)
            Text("Practice sessions · \(plan.source.inspection.practices)", tableName: "WebInspection")
            Text("Assessments · \(plan.source.inspection.assessments)", tableName: "WebInspection")
            Text("Already present · \(plan.duplicates)", tableName: "DirectionImport")
                .accessibilityIdentifier("restore-duplicates")
            Text("New rounds · \(plan.additions)", tableName: "DirectionImport")
                .accessibilityIdentifier("restore-new")
            Text("Save full trials on this device only. Settings, existing rounds and trends stay unchanged. PitchLab excludes these copies from CloudKit, Gist and WebDAV sync.", tableName: "WebRestore")
            if plan.source.inspection.controls + plan.source.inspection.matches > 0 {
                Text("Pitch Control · \(plan.source.inspection.controls)", tableName: "WebInspection")
                Text("Vocal Pitch Matching · \(plan.source.inspection.matches)", tableName: "WebInspection")
                Text("Includes original Web trial results and capture metadata. No recordings.", tableName: "WebRestore")
                    .accessibilityIdentifier("restore-vocal-disclosure")
                let count = plan.source.rows.count(where: \.hasConditions)
                if count > 0 {
                    Text("Rounds with training conditions · \(count). Restoring saves all fields, including device details and free-text notes that may identify you.", tableName: "WebRestore")
                        .accessibilityIdentifier("restore-conditions")
                }
            }
            if plan.newTraces > 0 {
                Toggle(isOn: Binding(
                    get: { traceConsent == plan.id },
                    set: { enabled in
                        guard review?.id == plan.id else { return }
                        traceConsent = enabled ? plan.id : nil
                    }
                )) {
                    Text("Save pitch traces on this device · \(plan.newTraces). Includes timing and estimated voice frequencies. No audio.", tableName: "WebRestore")
                }
                .accessibilityIdentifier("restore-traces")
            }
            if plan.additions > 0 {
                Button { confirm(plan) } label: {
                    Text("Restore new rounds locally", tableName: "WebRestore")
                }
                .disabled(plan.newTraces > 0 && traceConsent != plan.id)
                .accessibilityIdentifier("restore-confirm")
            }
            Button("Cancel", role: .cancel) { clear() }
                .accessibilityIdentifier("restore-cancel")
        }
        .pitchRow()
    }

    private var localCalendar: Calendar {
        var value = calendar
        value.timeZone = zone
        return value
    }

    @ViewBuilder
    private func browse(owner: UUID) -> some View {
        let current = filters
        let editor = exportIntent.filterScope
        let rows = current.rows(history.restoredSessions, calendar: localCalendar)
        RestoredHistoryFilters(filters: Binding(
            get: { filters },
            set: { value in
                guard phase == .active, history.webRestoreToken != nil, value != filters,
                      exportIntent.changeFilters(in: editor) else { return }
                filters = value
            }
        ), protocols: Set(history.restoredSessions.map(HistoryProtocol.init)))
        if current.dates.isInvalid(in: localCalendar) {
            Text("The start date must be on or before the end date.").pitchRow()
        } else if rows.isEmpty {
            Text("No records match these filters.").pitchRow()
        } else {
            if current.active {
                Text("Matching rounds · \(rows.count). Select rounds below to export. Comparisons still use all restored rounds.", tableName: "WebRestore")
                    .accessibilityIdentifier("restored-match-count")
                    .pitchRow()
            } else {
                WebSessionExport(intent: exportIntent)
            }
            Button {
                guard phase == .active, filters == current,
                      current.rows(history.restoredSessions, calendar: localCalendar) == rows else { return }
                exportIntent.begin(from: owner, history: history, visible: Set(rows.map(\.id)))
            } label: {
                Text("Select rounds to export", tableName: "WebRestore")
            }
            .accessibilityIdentifier("choose-web-rounds")
            .pitchRow()
            if rows.contains(where: {
                if case .direction(let entry) = $0 { return entry.mode == .assessment }
                return false
            }) {
                FixedEvidenceView(filter: .web(current), calendar: localCalendar)
            }
            localRounds(rows)
        }
    }

    private func localRounds(_ rows: [WebSession]) -> some View {
        Section {
            ForEach(rows.sorted { $0.start > $1.start }) { session in
                if let selection = exportIntent.selection {
                    Toggle(isOn: Binding(
                        get: {
                            exportIntent.selection?.id == selection.id &&
                                exportIntent.selection?.ids.contains(session.id) == true
                        },
                        set: { enabled in
                            guard phase == .active else { return }
                            exportIntent.set(session.id, enabled: enabled, in: selection.id, history: history)
                        }
                    )) {
                        switch session {
                        case .direction(let row): directionResult(row)
                        case .vocal(let vocal, _): vocalResult(vocal)
                        }
                    }
                    .accessibilityIdentifier(session.isVocal ? "select-web-vocal" : "select-web-direction")
                } else {
                    Group {
                        switch session {
                        case .direction(let row):
                            NavigationLink {
                                HistoryDetailView(source: .restored(row.id))
                            } label: {
                                directionResult(row)
                            }
                            .accessibilityIdentifier("restored-row")
                        case .vocal(let vocal, _):
                            Button {
                                guard phase == .active else { return }
                                do {
                                    details = try RestoredVocalDetails(id: vocal.id, history: history, vocals: vocals)
                                } catch { cannotOpen = true }
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    vocalResult(vocal)
                                    Text("Response details", tableName: "VocalFeedback").foregroundStyle(Color.pitch)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("restored-vocal-row")
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            removal = try? WebRestoreRemoval(session: session, history: history)
                        } label: {
                            Text("Remove copy", tableName: "WebRestore")
                        }
                    }
                }
            }
        } header: {
            Text("Restored Web rounds on this device", tableName: "WebRestore")
        }
        .pitchRow()
    }

    private func directionResult(_ row: ExchangeRow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.mode == .practice ? "Practice" : "Assessment").font(.headline)
            Text(row.webStart ?? row.completedAt, format: .dateTime.year().month().day().hour().minute())
            Text("\(row.level) cents")
            Text(verbatim: "\(row.correct) / \(row.total)").monospacedDigit()
        }
    }

    private func vocalResult(_ vocal: WebVocalInspection) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(vocal.control ? "Pitch Control" : "Vocal Pitch Matching").font(.headline)
            Text(vocal.startedAt, format: .dateTime.year().month().day().hour().minute())
            if let motion = vocal.motion.flatMap(VocalControl.Motion.init(rawValue:)) {
                Text(motion.title)
            } else {
                Text(vocal.assessment ? "Unassisted assessment" : (vocal.feedback == "guided" ? "Guided" : "Delayed feedback"))
            }
            if vocal.measurable > 0 {
                Text("Successful · \(vocal.successes) of \(vocal.measurable) measurable", tableName: "WebRestore")
            }
            Text("Unmeasurable · \(vocal.trials - vocal.measurable)", tableName: "WebRestore")
            if vocal.tracedTrials > 0 {
                Text("Pitch traces · \(vocal.tracedTrials)", tableName: "WebRestore")
            }
            if vocal.hasConditions {
                Text("Includes training conditions", tableName: "WebRestore")
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func prepare(_ url: URL, ticket: UUID, token: UUID) {
        reading = Task {
            defer { if request == ticket { reading = nil; request = nil } }
            do {
                let source = try await WebRestoreSource.read(url)
                guard request == ticket, phase == .active, !Task.isCancelled else { return }
                review = try WebRestoreReview(source: source, history: history, token: token, vocals: vocals)
            } catch {
                guard request == ticket, phase == .active, !Task.isCancelled else { return }
                message = "Cannot restore this backup. Check its format, size, storage and conflicting IDs."
            }
        }
    }

    private func confirm(_ plan: WebRestoreReview) {
        guard phase == .active, review?.id == plan.id else { return }
        let consent = traceConsent
        traceConsent = nil
        review = nil
        do {
            undo = try plan.confirm(in: history, allowingTracesFor: consent)
            message = filters.active
                ? "Saved to restored Web rounds. Clear filters to see all rounds."
                : "Saved to restored Web rounds in History. Swipe a round to remove its local copy."
        } catch {
            message = "Could not verify this change. Check History before trying again."
        }
    }

    private func remove(_ plan: WebRestoreRemoval) {
        guard phase == .active else { return }
        undo = nil
        do {
            try plan.confirm(in: history)
            message = "Removed local copies."
        } catch {
            message = "Could not verify this change. Check History before trying again."
        }
    }

    private func clear() {
        exportIntent.reset()
        details = nil
        cannotOpen = false
        request = nil
        reading?.cancel()
        reading = nil
        picking = false
        traceConsent = nil
        review = nil
        removal = nil
        undo = nil
        message = nil
    }
}

private struct RestoredHistoryFilters: View {
    @Binding var filters: RestoredFilters
    let protocols: Set<HistoryProtocol>
    @State private var expanded = false

    var body: some View {
        Section {
            Button { expanded.toggle() } label: {
                Label(filters.active ? "History filters active" : "History filters",
                      systemImage: "line.3.horizontal.decrease.circle")
            }
            .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("restored-filters")
            if expanded {
                Text("Completed Web rounds only. Dates use local start time. Cents filter pitch difference or matching tolerance.", tableName: "WebRestore")
                Picker("Exercise", selection: $filters.exercise) {
                    Text("All exercises").tag(nil as RestoredFilters.Exercise?)
                    Text("Pitch Direction").tag(Optional(RestoredFilters.Exercise.direction))
                    Text("Pitch Control").tag(Optional(RestoredFilters.Exercise.control))
                    Text("Vocal Pitch Matching").tag(Optional(RestoredFilters.Exercise.matching))
                }
                .accessibilityIdentifier("restored-exercise")
                HistoryProtocolPicker(selection: $filters.webProtocol, available: protocols)
                    .accessibilityIdentifier("restored-protocol")
                Picker("Mode", selection: $filters.mode) {
                    Text("All modes").tag(nil as DirectionMode?)
                    Text("Practice").tag(Optional(DirectionMode.practice))
                    Text("Assessment").tag(Optional(DirectionMode.assessment))
                }
                .accessibilityIdentifier("restored-mode")
                Picker("Feedback", selection: $filters.feedback) {
                    Text("All feedback").tag(nil as String?)
                    Text("Immediate", tableName: "WebRestore").tag(Optional("immediate"))
                    Text("Final", tableName: "WebRestore").tag(Optional("final"))
                    Text("Guided").tag(Optional("guided"))
                    Text("Delayed feedback").tag(Optional("delayed"))
                    Text("Unassisted assessment").tag(Optional("unassisted"))
                }
                .accessibilityIdentifier("restored-feedback")
                Picker(selection: $filters.difficulty) {
                    Text("Any level or motion", tableName: "WebRestore").tag(nil as String?)
                    ForEach(VocalControl.Motion.allCases, id: \.self) { value in
                        Text(value.title).tag(Optional(value.rawValue))
                    }
                    ForEach(DirectionRound.levels, id: \.self) { cents in
                        Text("\(cents) cents").tag(Optional(String(cents)))
                    }
                } label: {
                    Text("Level or motion", tableName: "WebRestore")
                }
                .accessibilityIdentifier("restored-level")
                date("From date", $filters.from)
                date("To date", $filters.through)
            }
            if filters.active {
                Button("Clear filters") { filters = RestoredFilters() }
                    .accessibilityIdentifier("restored-clear-filters")
            }
        }
        .pitchRow()
    }

    @ViewBuilder
    private func date(_ title: LocalizedStringKey, _ value: Binding<Date?>) -> some View {
        if value.wrappedValue != nil {
            DatePicker(title, selection: Binding(
                get: { value.wrappedValue ?? .now },
                set: { if value.wrappedValue != nil { value.wrappedValue = $0 } }
            ), displayedComponents: .date)
            Button("Remove date filter") { value.wrappedValue = nil }
                .accessibilityLabel(Text("Remove date filter") + Text(": ") + Text(title))
        } else {
            Button(title) { value.wrappedValue = .now }
        }
    }
}
