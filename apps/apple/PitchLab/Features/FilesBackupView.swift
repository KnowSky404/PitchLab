import SwiftUI
import UniformTypeIdentifiers

struct FilesBackupView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var review: FilesReview?
    @State private var reader: Task<Void, Never>?
    @State private var session = UUID()
    @State private var grant: UUID?
    @State private var include = false
    @State private var visible = false
    @State private var picking = false
    @State private var exporting = false
    @State private var webLease: HistoryStore.WebExportLease?
    @State private var document: HistoryReportDocument?
    @State private var name = ""
    @State private var notice: LocalizedStringKey?

    private var available: Bool { visible && phase == .active && history.fileScope != nil }
    private var title: Text { Text("Backup and restore", tableName: "FilesBackup") }

    var body: some View {
        let ticket = session
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        Form {
            if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.filesRecoveryRequired {
                Text("Could not verify rollback. Keep your file and check History and Settings before retrying.", tableName: "FilesBackup")
                    .foregroundStyle(Color.pitchNegative).accessibilityIdentifier("files-recovery").pitchRow()
            } else if history.fileScope == nil {
                Text("Requires local history with iCloud sync off and verified storage. Reopen the app if storage is unavailable.", tableName: "AppleBackupFiles").pitchRow()
            } else if let review {
                preview(review)
            } else if reader != nil {
                ProgressView().pitchRow()
                Button("Cancel", role: .cancel) { if ticket == session { reset() } }.pitchRow()
            } else {
                if let notice {
                    Text(notice, tableName: "FilesBackup").accessibilityIdentifier("files-notice").pitchRow()
                }
                Section {
                    Button { if ready(ticket) { picking = true } } label: {
                        Text("Choose a backup to restore", tableName: "AppleBackupFiles")
                    }
                    .accessibilityIdentifier("files-select")
                } footer: {
                    Text("Review one Apple Files v2 or Web sync v1/v2 backup before restoring. For older score files use Apple score backups.", tableName: "FilesBackup")
                }
                .pitchRow()
                Section {
                    Toggle(isOn: Binding(get: { include }, set: { if ready(ticket) { include = $0 } })) {
                        Text("Include available trial details in this export", tableName: "FilesBackup")
                    }
                    .accessibilityIdentifier("files-include")
                    Button { prepare(.apple, ticket) } label: {
                        Text("Review Apple backup", tableName: "FilesBackup")
                    }
                    .accessibilityIdentifier("files-apple")
                    Text("Five settings and completed Apple Pitch Direction scores. Only answers saved with per-round consent can travel. Older scores stay summaries.", tableName: "FilesBackup")
                        .font(.footnote)
                    Button { prepare(.web, ticket) } label: {
                        Text("Review Web backup", tableName: "FilesBackup")
                    }
                    .accessibilityIdentifier("files-web")
                    Text("Five settings only by default. With details on, include all restored Web sessions, including vocal results and condition notes. No Apple scores.", tableName: "FilesBackup")
                        .font(.footnote)
                } footer: {
                    Text("No shared or iCloud records, unfinished rounds, native vocal results, audio or traces. Files may sync plaintext to your chosen provider.", tableName: "FilesBackup")
                }
                .pitchRow()
                NavigationLink { VocalFilesView() } label: {
                    Label { Text("Apple vocal backups", tableName: "VocalFiles") }
                        icon: { Image(systemName: "waveform") }
                }.accessibilityIdentifier("vocal-files").pitchRow()
            }
        }
        .pitchListPage()
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(picking || exporting)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            guard available, ticket == session, reader == nil, review == nil else { return }
            guard case .success(let urls) = result, urls.count == 1, let selected = urls.first else {
                reset()
                return
            }
            reader = Task {
                do {
                    let bytes = try await DirectionFileInput.selectedBytes(selected)
                    guard available, ticket == session, !Task.isCancelled else { return }
                    let plan = try FilesReview(history: history, vocals: vocals, store: .device, restoring: bytes)
                    reset()
                    review = plan
                } catch {
                    if ticket == session && !Task.isCancelled { fail(error) }
                }
            }
        } onCancellation: {
            if ticket == session { reset() }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: name) { result in
            guard session == ticket else { return }
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                notice = "Could not verify the save. Check the destination before trying again."
            }
        }
        .onChange(of: exporting) {
            if !exporting {
                document = nil
                webLease = nil
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; reset() }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onChange(of: history.fileScope) { reset() }
    }

    private func ready(_ ticket: UUID) -> Bool {
        available && session == ticket && !picking && !exporting && reader == nil && review == nil
    }

    private func prepare(_ profile: FilesReview.Profile, _ ticket: UUID) {
        guard ready(ticket) else { return }
        do {
            let plan = try FilesReview(history: history, vocals: vocals, store: .device, exporting: profile, details: include)
            reset()
            review = plan
        } catch { fail(error) }
    }

    @ViewBuilder private func preview(_ plan: FilesReview) -> some View {
        let file = plan.file
        let prefs = file.settings
        Section {
            if plan.restoring {
                // The canonical export name is not the selected document's name.
                sourceTitle(file).font(.headline).accessibilityIdentifier("files-source")
            } else {
                Text(verbatim: file.name).font(.headline).accessibilityIdentifier("files-name")
            }
            Text("Completed rounds · \(file.count)", tableName: "FilesBackup").accessibilityIdentifier("files-count")
            Text("Rounds with trial details · \(file.detailed)", tableName: "FilesBackup")
            if file.vocalCount > 0 {
                Text("Web vocal rounds · \(file.vocalCount)", tableName: "FilesBackup")
                Text("May contain sensitive vocal measurements and condition notes.", tableName: "FilesBackup")
            }
            if plan.restoring {
                Text("New rounds · \(plan.additions)", tableName: "DirectionImport").accessibilityIdentifier("files-new")
                Text("Already present · \(file.count - plan.additions)", tableName: "DirectionImport")
                Text("Settings that will change · \(plan.changedSettings)", tableName: "FilesBackup")
            }
            let old = plan.previousSettings
            setting("theme", Text("Appearance"), old?.theme, prefs.theme) {
                Text((PitchAppearance(rawValue: $0.rawValue) ?? .system).title)
            }
            setting("volume", Text("Reference tone level"), old?.volume, prefs.volume) {
                Text(Double($0) / 100, format: .percent)
            }
            if let old, prefs.volume > old.volume {
                Label {
                    Text("The reference tone level will increase. Lower your device volume before listening.",
                         tableName: "FilesBackup")
                } icon: { Image(systemName: "speaker.wave.3") }
                .accessibilityIdentifier("files-level-increase")
            }
            setting("difficulty", Text("Default practice difficulty", tableName: "DirectionPractice"),
                    old?.difficulty, prefs.difficulty) { Text("\($0) cents") }
            setting("solfege", Text("Show solfège"), old?.solfege, prefs.solfege) {
                Text($0 ? "On" : "Off", tableName: "WebInspection")
            }
            setting("goal", Text("Practice goal", tableName: "DirectionPractice"), old?.target, prefs.target) {
                Text(Double($0) / 100, format: .percent)
            }
        }.pitchRow().privacySensitive()
        Section {
            if let effect = plan.restoreEffect {
                destination(effect).accessibilityIdentifier("files-effect")
                if effect != .unchanged {
                    Text("Only this device changes. Existing scores stay unchanged. No automatic undo.", tableName: "FilesBackup")
                }
            } else {
                Text("Save a new plaintext file containing these settings, IDs and completion dates. Your Files destination may sync a copy.", tableName: "FilesBackup")
            }
            if file.detailed > 0, plan.restoreEffect != .unchanged {
                Toggle(isOn: Binding(get: { grant == plan.id }, set: {
                    guard available, review?.id == plan.id else { return }
                    grant = $0 ? plan.id : nil
                })) {
                    if plan.restoreEffect == .settingsOnly {
                        Text("Allow this file with trial details for settings only. No details will be added or replaced.",
                             tableName: "FilesBackup")
                    } else {
                        Text(plan.restoring ? "Restore these trial details on this device" : "Include these trial details in the file",
                             tableName: "FilesBackup")
                    }
                }.accessibilityIdentifier("files-authorize")
            }
            if plan.restoreEffect != .unchanged {
                Button { confirm(plan) } label: {
                    Text(plan.restoring ? "Confirm restore" : "Continue to Files", tableName: "FilesBackup")
                }
                .accessibilityIdentifier("files-confirm")
                .disabled(file.detailed > 0 && grant != plan.id)
            }
            Button("Cancel", role: .cancel) { if review?.id == plan.id { reset() } }
                .accessibilityIdentifier("files-cancel")
        }.pitchRow()
    }

    @ViewBuilder
    private func setting<Value: Equatable>(_ id: String, _ label: Text, _ current: Value?, _ incoming: Value,
                                           format: (Value) -> Text) -> some View {
        if let current {
            VStack(alignment: .leading, spacing: 4) {
                label.font(.headline)
                if current == incoming {
                    Text("Unchanged · \(format(current))", tableName: "FilesBackup")
                } else {
                    Text("Current · \(format(current))", tableName: "WebInspection")
                        .foregroundStyle(Color.pitchMuted)
                    Text("After restore · \(format(incoming))", tableName: "FilesBackup")
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("files-setting-" + id)
        } else {
            LabeledContent { format(incoming) } label: { label }
        }
    }

    private func sourceTitle(_ file: FilesBackup) -> Text {
        switch file {
        case .apple: Text("Apple Files v2 backup", tableName: "FilesBackup")
        case .web: Text("Web sync backup", tableName: "FilesBackup")
        }
    }

    private func destination(_ effect: FilesReview.RestoreEffect) -> Text {
        switch effect {
        case .unchanged: Text("Nothing to restore. Settings and records already match.", tableName: "FilesBackup")
        case .settingsOnly: Text("Only settings will change. No rounds will be added.", tableName: "FilesBackup")
        case .appleRounds: Text("New rounds go to History → Imported Apple rounds.", tableName: "FilesBackup")
        case .webRounds: Text("New rounds go to History → Restored Web rounds on this device.", tableName: "FilesBackup")
        }
    }

    private func confirm(_ plan: FilesReview) {
        guard available, review?.id == plan.id, !exporting else { return }
        do {
            let data = try plan.confirm(allowingDetails: grant)
            reset()
            if let data {
                if case .web(_, let rows) = plan.file, !rows.isEmpty {
                    webLease = try history.beginWebExport()
                }
                document = HistoryReportDocument(content: data, format: .json)
                name = plan.file.name
                exporting = true
            } else {
                switch plan.restoreEffect {
                case .settingsOnly: notice = "Settings restored. No rounds added."
                case .appleRounds: notice = "Restored to History → Imported Apple rounds."
                case .webRounds: notice = "Restored to History → Restored Web rounds on this device."
                case .unchanged, nil: break
                }
            }
        } catch { fail(error) }
    }

    private func reset() {
        session = UUID()
        reader?.cancel()
        reader = nil
        review?.cancel()
        review = nil
        grant = nil
        include = false
        notice = nil
        picking = false
        document = nil
        webLease = nil
        exporting = false
    }

    private func fail(_ error: Error) {
        reset()
        switch error {
        case ManualError.tooLarge: notice = "Limit exceeded. Use at most 950,000 bytes, 5,000 rounds and 50 Apple answer sets per mode."
        case ManualError.conflict: notice = "Conflicting IDs or changed local data. Check History and review again."
        case ManualError.uncertain: history.requireFilesRecovery()
        case ManualError.missing: notice = "No restored Web sessions. Turn off trial details for a settings-only file."
        case FilesIssue.interrupted: notice = "This backup includes unfinished records. Only complete sessions are supported."
        case FilesIssue.traces: notice = "This backup contains vocal traces. No records were transferred."
        case FilesIssue.preferences: notice = "Settings cannot be represented exactly. Check the volume and practice settings."
        default: notice = "Unsupported version, invalid fields or unreadable file. Keep the original backup."
        }
    }
}

struct ImportedFilesView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var phase

    var body: some View {
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let title = Text("Imported Apple rounds", tableName: "FilesBackup")
        List {
            if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if phase == .active && !history.importedFileRows.isEmpty {
                ForEach(history.importedFileRows.sorted { $0.score.completedAt > $1.score.completedAt }) { item in
                    NavigationLink {
                        HistoryDetailView(source: .imported(item.id))
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.score.mode == .practice ? "Practice" : "Assessment")
                            Text(item.score.completedAt, format: .dateTime.year().month().day().hour().minute())
                            Text(verbatim: "\(item.score.correct) / \(item.score.total)")
                        }
                    }.accessibilityIdentifier("files-round").pitchRow()
                }
            } else {
                Text("Imported Apple rounds are unavailable.", tableName: "FilesBackup").pitchRow()
            }
        }
        .privacySensitive()
        .pitchListPage()
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
