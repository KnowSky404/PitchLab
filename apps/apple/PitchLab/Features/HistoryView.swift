import SwiftUI
import UniformTypeIdentifiers

struct HistoryView: View {
    @Environment(VocalHistory.self) private var vocals
    @Environment(HistoryStore.self) private var history
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.scenePhase) private var scene
    @State private var vocalAttempts: [VocalAttempt]? = []
    @State private var assessmentAttempts: AttemptList? = AttemptList()
    @State private var attempts: AttemptList? = AttemptList()
    @State private var selection = HistorySelection()
    @State private var filtersExpanded = false
    @State private var exportDocument: HistoryReportDocument?
    @State private var presentingExporter = false
    @State private var showingExportError = false

    private var displayCalendar: Calendar {
        var value = calendar
        value.timeZone = timeZone
        return value
    }

    private var syncStatusNeedsAttention: Bool {
        history.status != .local && (history.status != .reconciled || !history.usingCloudArchive)
    }

    var body: some View {
        let localCalendar = displayCalendar
        let nativeEntries = history.entries
        let exchangeEntries = history.sharedHistory
        let hasFiles = !history.importedFileRows.isEmpty
        let hasRestored = history.webRestoreToken != nil && !history.restoredSessions.isEmpty
        let saved = vocals.visibleSummaries
        let hasApple = !nativeEntries.isEmpty || !saved.isEmpty || vocalAttempts?.isEmpty == false ||
            attempts?.rows.isEmpty == false || assessmentAttempts?.rows.isEmpty == false
        let hasRecords = hasApple || !exchangeEntries.isEmpty
        let voice = saved.filter { selection.matches($0, in: localCalendar) }
        let unfinishedVoice = vocalAttempts?.filter { selection.matches($0, in: localCalendar) }
        let practices = attempts?.rows.filter { selection.matches($0, in: localCalendar) }
        let assessments = assessmentAttempts?.rows.filter { selection.matches($0, in: localCalendar) }
        let native = nativeEntries.filter {
            selection.matches(mode: $0.mode, level: $0.level, date: $0.completedAt, in: localCalendar)
        }
        let shared = exchangeEntries.filter {
            selection.matches(
                source: $0.isWeb ? .webExchange : .appleExchange, mode: $0.mode,
                level: $0.level, date: $0.completedAt, in: localCalendar
            )
        }
        List {
            if history.storageError {
                Label("Local history could not be read or saved.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.pitchNegative)
                    .pitchRow()
            }
            if history.supported && syncStatusNeedsAttention { HistoryStatus().pitchRow() }
            if history.exchangeError {
                Label("Shared records could not be verified.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.pitchNegative)
                    .pitchRow()
            }
            if history.restoreError {
                Text("Restored Web rounds could not be verified. Keep your backup and reopen the app.", tableName: "WebRestore")
                    .foregroundStyle(Color.pitchNegative)
                    .pitchRow()
            }
            if history.filesError {
                Text("Imported Apple rounds could not be verified. Keep your file.", tableName: "FilesBackup")
                    .foregroundStyle(Color.pitchNegative).pitchRow()
            }
            if history.vocalArchiveFailed {
                Text("Restored vocal summaries cannot be verified. Keep the original backup.", tableName: "VocalFiles")
                    .foregroundStyle(Color.pitchNegative).pitchRow()
            }
            if vocals.failed {
                VocalHistorySection(filtered: selection.isActive ? voice : nil)
                    .id(selection.isActive)
            }
            if vocalAttempts == nil {
                VocalAttemptSection(rows: $vocalAttempts, filtered: selection.isActive ? unfinishedVoice : nil)
            }
            if attempts == nil {
                AttemptSection(mode: .practice, list: $attempts, filtered: selection.isActive ? practices : nil)
            }
            if assessmentAttempts == nil {
                AttemptSection(mode: .assessment, list: $assessmentAttempts, filtered: selection.isActive ? assessments : nil)
            }
            if hasRecords || selection.isActive {
                HistoryFilters(selection: $selection, expanded: $filtersExpanded, protocols: availableProtocols(exchangeEntries, hasApple: hasApple))
            }
            if selection.isInvalid(in: localCalendar) {
                Label("The start date must be on or before the end date.", systemImage: "exclamationmark.circle")
                    .foregroundStyle(Color.pitchNegative)
                    .accessibilityIdentifier("history-invalid-range")
                    .pitchRow()
            } else if selection.isActive && native.isEmpty && shared.isEmpty && voice.isEmpty &&
                        unfinishedVoice?.isEmpty == true && practices?.isEmpty == true &&
                        assessments?.isEmpty == true && !vocals.failed && !history.storageError && !history.exchangeError {
                Text("No records match these filters.")
                    .foregroundStyle(Color.pitchMuted)
                    .accessibilityIdentifier("history-no-filter-matches")
                    .pitchRow()
            }
            if selection.isActive && (hasRestored || !saved.isEmpty || vocalAttempts?.isEmpty == false ||
                                      attempts?.rows.isEmpty == false || assessmentAttempts?.rows.isEmpty == false) {
                Text("Clear filters to manage checkpoints or open vocal reports and restored Web sessions.", tableName: "NativeFilters")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
                    .pitchRow()
            }
            if vocalAttempts != nil && attempts != nil && assessmentAttempts != nil && !hasRecords &&
                !hasFiles && !hasRestored && !history.hasRestoredVocal && !history.restoreError && !vocals.failed && !selection.isActive &&
                !history.storageError && !history.exchangeError && !history.filesError && !history.vocalArchiveFailed {
                ContentUnavailableView {
                    Label("No sessions yet", systemImage: "clock")
                } description: {
                    Text("Finish a Pitch Direction round to see your results here.")
                        .foregroundStyle(Color.pitchMuted)
                } actions: {
                    NavigationLink("Practice Pitch Direction") { DirectionView() }
                        .buttonStyle(PitchActionStyle(role: .secondary))
                        .controlSize(.large)
                }
                .listRowBackground(Color.clear)
            } else if !native.isEmpty {
                Section("Pitch Direction · Apple app history") {
                    ForEach(native) { entry in
                        NavigationLink {
                            HistoryDetailView(source: .native(entry.id))
                        } label: {
                            HistoryRow(entry: entry)
                        }
                        .accessibilityIdentifier("history-\(entry.mode.rawValue)")
                        .pitchRow()
                    }
                }
            }
            if !vocals.failed {
                VocalHistorySection(filtered: selection.isActive ? voice : nil)
                    .id(selection.isActive)
            }
            if !shared.isEmpty {
                Section("Shared Pitch Direction") {
                    ForEach(shared) { row in
                        NavigationLink {
                            HistoryDetailView(source: .shared(row.id))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(row.isWeb ? "Web · Full trials" : "Apple · Summary only")
                                    .font(.headline)
                                HStack {
                                    Text(row.mode == .practice ? "Practice" : "Assessment")
                                    Text(verbatim: "· \(row.level)")
                                    Text("cents")
                                }
                                Text(row.completedAt, format: .dateTime.year().month().day().hour().minute())
                                    .foregroundStyle(Color.pitchMuted)
                                Text(verbatim: "\(row.correct) / \(row.total)")
                                    .font(.title3.bold().monospacedDigit())
                                    .foregroundStyle(Color.pitch)
                                Text("Correct answers").font(.caption)
                            }
                            .padding(.vertical, 6)
                            .accessibilityElement(children: .combine)
                        }
                        .accessibilityIdentifier(row.isWeb ? "exchange-web" : "exchange-apple")
                        .pitchRow()
                    }
                }
            }
            if vocalAttempts != nil && unfinishedVoice?.isEmpty != true {
                VocalAttemptSection(rows: $vocalAttempts, filtered: selection.isActive ? unfinishedVoice : nil)
            }
            if attempts != nil && practices?.isEmpty != true {
                AttemptSection(mode: .practice, list: $attempts, filtered: selection.isActive ? practices : nil)
            }
            if assessmentAttempts != nil && assessments?.isEmpty != true {
                AttemptSection(mode: .assessment, list: $assessmentAttempts, filtered: selection.isActive ? assessments : nil)
            }
            if native.contains(where: { $0.mode == .assessment }) {
                FixedEvidenceView(filter: .device(selection), calendar: localCalendar)
            }
            if history.hasReportScores(selection, in: localCalendar) {
                HistoryExport(selection: selection, calendar: localCalendar) { format in
                    prepareExport(format, in: localCalendar)
                }
            }
            Section("More records and tools") {
                ComparisonFilesLink().pitchRow()
                if !history.vocalArchiveFailed && history.hasRestoredVocal && !selection.isActive {
                    NavigationLink { RestoredVocalView() } label: {
                        Label { Text("Restored Apple vocal summaries", tableName: "LocalClear") }
                            icon: { Image(systemName: "externaldrive") }
                    }.accessibilityIdentifier("vocal-imports").pitchRow()
                }
                if hasFiles && !selection.isActive {
                    NavigationLink {
                        ImportedFilesView()
                    } label: {
                        Label { Text("Imported Apple rounds", tableName: "FilesBackup") }
                            icon: { Image(systemName: "externaldrive") }
                    }
                    .accessibilityIdentifier("files-library").pitchRow()
                }
                if hasRestored && !selection.isActive {
                    NavigationLink {
                        WebRestoreView()
                    } label: {
                        Label {
                            Text("Restored Web rounds on this device", tableName: "WebRestore")
                        } icon: {
                            Image(systemName: "internaldrive")
                        }
                    }
                    .accessibilityIdentifier("restored-history")
                    .pitchRow()
                }
                if !saved.isEmpty && !selection.isActive {
                    NavigationLink {
                        VocalReportsView()
                    } label: {
                        Label("Vocal reports", systemImage: "chart.bar.doc.horizontal")
                    }
                    .accessibilityIdentifier("vocal-reports")
                    .pitchRow()
                }
            }
            if history.supported && !syncStatusNeedsAttention {
                Section("Training history") { HistoryStatus().pitchRow() }
            }
        }
        .pitchListPage()
        .pitchNavigationTitle("History")
        .onAppear {
            history.refresh()
            refreshAttempts()
        }
        .onChange(of: scene) { refreshAttempts() }
        // Keep presentation attached even when the export row scrolls offscreen.
        .fileExporter(
            isPresented: $presentingExporter, document: exportDocument,
            contentType: exportDocument?.format.contentType ?? .commaSeparatedText,
            defaultFilename: exportDocument?.format.filename ?? HistoryReportFormat.csv.filename
        ) { result in
            exportDocument = nil
            if case let .failure(error) = result,
               (error as? CocoaError)?.code != .userCancelled {
                showingExportError = true
            }
        }
        .alert("Couldn’t export training history", isPresented: $showingExportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("No records were changed. Check the filters and completed device rounds before retrying.")
        }
    }

    private func availableProtocols(_ shared: [ExchangeRow], hasApple: Bool) -> Set<HistoryProtocol> {
        var options: Set<HistoryProtocol> = hasApple ? [.noWebID] : []
        for row in shared { options.insert(row.isWeb ? .direction : .noWebID) }
        return options
    }

    private func refreshAttempts() {
        vocalAttempts = scene == .active ? try? vocals.attempts.load() : []
        attempts = scene == .active ? try? history.unfinished(.practice) : AttemptList()
        assessmentAttempts = scene == .active ? try? history.unfinished(.assessment) : AttemptList()
    }

    private func prepareExport(_ format: HistoryReportFormat, in calendar: Calendar) {
        guard !presentingExporter, history.hasReportScores(selection, in: calendar) else { return }
        do {
            let rows = try history.manualRows().filter {
                selection.matches(mode: $0.mode, level: $0.level, date: $0.completedAt, in: calendar)
            }
            guard !rows.isEmpty else {
                showingExportError = true
                return
            }
            exportDocument = HistoryReportDocument(content: try format.encode(rows), format: format)
            presentingExporter = true
        } catch {
            showingExportError = true
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 6) {
                // Keep the mode whole before falling back to a second
                // line; three independently compressed text views formerly
                // hyphenated "Assessment" even at normal phone sizes.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Text(entry.mode == .practice ? "Practice" : "Assessment")
                        Text(verbatim: "· \(entry.level)")
                        Text("cents")
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(entry.mode == .practice ? "Practice" : "Assessment")
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 6) {
                            Text(verbatim: "\(entry.level)")
                            Text("cents")
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .font(.headline)
                Text(entry.completedAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.subheadline)
                    .foregroundStyle(Color.pitchMuted)
            }
            if !type.isAccessibilitySize { Spacer() }
            VStack(alignment: type.isAccessibilitySize ? .leading : .trailing, spacing: 4) {
                Text(verbatim: "\(entry.correct) / \(entry.total)")
                    .font(.title3.bold().monospacedDigit())
                    .foregroundStyle(Color.pitch)
                Text("Correct answers").font(.caption)
            }
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}

struct HistorySettings: View {
    @Environment(HistoryStore.self) private var history

    var body: some View {
        Section {
            if history.supported {
                Toggle("Sync new rounds with iCloud", isOn: Binding(
                    get: { history.enabled },
                    set: { $0 ? history.enable() : history.disable() }
                ))
                .disabled(!history.enabled && history.status == .checking)
                .pitchRow()
                if history.enabled {
                    Button("Check iCloud now") { history.refresh() }
                        .disabled(history.status == .checking)
                        .pitchRow()
                }
            }
            HistoryStatus().pitchRow()
        } header: {
            Text("Training history")
        } footer: {
            if history.supported {
                Text("Only new scores saved with a verified account sync to its private iCloud database. Device-only scores are excluded from iCloud. Turning sync off hides that account’s history without deleting it.")
            } else {
                Text("Training history is saved on this device. You can still use Manual Sync.")
            }
        }
    }
}

private struct HistoryStatus: View {
    @Environment(HistoryStore.self) private var history

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch history.status {
            case .local:
                if history.supported {
                    Label("iCloud sync off", systemImage: "internaldrive")
                        .accessibilityIdentifier("local-history")
                } else {
                    Label("iCloud sync is not included in this build", systemImage: "internaldrive")
                        .accessibilityIdentifier("offline-history")
                }
            case .checking:
                Label("Checking iCloud…", systemImage: "arrow.triangle.2.circlepath")
            case .reconciled:
                Label("Last iCloud check succeeded", systemImage: "checkmark.icloud")
            case .unavailable:
                Label("Could not verify iCloud. Check your account and connection.", systemImage: "icloud.slash")
            case .changed:
                Label("Account changed. Reconnect with the original account or turn sync off.", systemImage: "icloud.slash")
            case .pending:
                Label("iCloud check incomplete. Try again later.", systemImage: "clock")
            case .invalid:
                Label("History conflict. Sync paused to protect your records.", systemImage: "exclamationmark.icloud")
            }
            if let diagnostic = history.cloudDiagnostic {
                Text("iCloud support code: \(diagnostic.supportCode)")
                    .font(.footnote.monospaced())
                    .textSelection(.enabled)
            }
            if !history.usingCloudArchive && history.status != .local {
                Text("Only device history is visible. New rounds stay on this device.")
                    .font(.footnote)
            }
        }
    }
}
