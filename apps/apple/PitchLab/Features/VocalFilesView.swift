import PitchLabCore
import SwiftUI
import UniformTypeIdentifiers

private extension VocalSummary.Mode {
    var fileLabel: LocalizedStringKey {
        switch self {
        case .control: "Pitch Control"
        case .guided: "Matching · Guided"
        case .delayed: "Matching · Delayed"
        case .unassisted: "Matching · Unassisted"
        }
    }
}

struct VocalFilesView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var visible = false
    @State private var ticket = UUID()
    @State private var review: VocalFileReview?
    @State private var grant: UUID?
    @State private var reader: Task<Void, Never>?
    @State private var picking = false
    @State private var exporting = false
    @State private var document: HistoryReportDocument?
    @State private var exportLease: VocalHistory.ExportLease?
    @State private var notice: LocalizedStringKey?

    private var available: Bool { visible && phase == .active && history.vocalFileScope != nil }
    private var title: Text { Text("Apple vocal backups", tableName: "VocalFiles") }

    var body: some View {
        let current = ticket
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        Form {
            if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.filesRecoveryRequired {
                Text("Storage could not be verified. Changes may be partial. Stop and check History before retrying.", tableName: "LocalClear").pitchRow()
            } else if history.vocalArchiveFailed {
                Text("Restored vocal summaries cannot be verified. Keep the original backup.", tableName: "VocalFiles").pitchRow()
            } else if history.vocalFileScope == nil {
                Text("Requires local history with iCloud sync off and verified storage. Reopen the app if storage is unavailable.", tableName: "AppleBackupFiles").pitchRow()
            } else if let review {
                preview(review)
            } else if reader != nil {
                ProgressView().pitchRow()
                Button("Cancel", role: .cancel) { if current == ticket { reset() } }.pitchRow()
            } else {
                if let notice {
                    Text(notice, tableName: "VocalFiles").accessibilityIdentifier("voice-notice").pitchRow()
                }
                Section {
                    Text("Apple vocal v1 · Completed summaries only. No settings, answers, audio, traces, notes, recording setup or extra indicators.", tableName: "VocalFiles")
                    Button { if ready(current) { picking = true } } label: {
                        Text("Choose an Apple vocal backup", tableName: "VocalFiles")
                    }.accessibilityIdentifier("voice-choose")
                    Button { if ready(current) { prepare(.export(.device)) } } label: {
                        Text("Review on-device summaries", tableName: "VocalFiles")
                    }.accessibilityIdentifier("voice-device")
                    if history.hasRestoredVocal {
                        Button { if ready(current) { prepare(.export(.restored)) } } label: {
                            Text("Review restored summaries", tableName: "VocalFiles")
                        }.accessibilityIdentifier("voice-restored")
                    }
                } footer: {
                    Text("Rounds with saved traces are skipped in full. Restored results stay separate from device training and sync. Manage them under Clear local training data.", tableName: "VocalFiles")
                }.pitchRow()
            }
        }
        .id(ticket)
        .pitchListPage()
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .disabled(picking || exporting)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            guard current == ticket, available, reader == nil, review == nil else { return }
            guard case .success(let urls) = result, urls.count == 1, let selected = urls.first else {
                reset()
                return
            }
            reader = Task {
                do {
                    let data = try await DirectionFileInput.selectedBytes(selected)
                    guard current == ticket, available, !Task.isCancelled else { return }
                    prepare(.restore(data))
                } catch {
                    if current == ticket && !Task.isCancelled { fail(error) }
                }
            }
        } onCancellation: {
            if current == ticket { reset() }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: VocalFiles.filename) { result in
            guard current == ticket else { return }
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                notice = "Could not verify the save. Check the destination before trying again."
            }
        }
        .onChange(of: exporting) {
            if !exporting {
                document = nil
                exportLease = nil
            }
        }
        .onAppear { visible = true }
        .onDisappear { visible = false; reset() }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onChange(of: history.vocalFileScope) { reset() }
        .onChange(of: history.vocalRevision) { if review != nil || reader != nil || exporting { reset() } }
        .onChange(of: vocals.revision) { if review != nil || reader != nil || exporting { reset() } }
    }

    @ViewBuilder private func preview(_ plan: VocalFileReview) -> some View {
        Section {
            Text(plan.file.source == .device ? "Apple vocal v1 · Device results" : "Apple vocal v1 · Restored copies",
                 tableName: "VocalFiles").font(.headline).accessibilityIdentifier("voice-source")
            Text("Completed rounds · \(plan.file.rows.count)", tableName: "FilesBackup")
                .accessibilityIdentifier("voice-count")
            if plan.restoring {
                Text("New rounds · \(plan.additions)", tableName: "DirectionImport").accessibilityIdentifier("voice-new")
                Text("Already present · \(plan.file.rows.count - plan.additions)", tableName: "DirectionImport")
            } else {
                Text("Skipped with traces · \(plan.excluded)", tableName: "VocalFiles")
            }
            ForEach([VocalSummary.Mode.control, .guided, .delayed, .unassisted], id: \.rawValue) { mode in
                LabeledContent { Text(verbatim: String(plan.file.rows.count { $0.mode == mode })) }
                label: { Text(mode.fileLabel, tableName: "LocalClear") }
            }
            DisclosureGroup {
                Text(verbatim: "SHA-256 · " + plan.checksum)
                    .font(.caption.monospaced())
                ForEach(plan.file.rows) { row in
                    VStack(alignment: .leading) {
                        Text(row.mode.fileLabel, tableName: "LocalClear")
                        Text(verbatim: row.id.uuidString).font(.caption.monospaced())
                    }
                }
            } label: {
                Text("Review checksum and round IDs", tableName: "VocalFiles")
            }
        }.privacySensitive().pitchRow()
        Section {
            Text("Contains round IDs, dates, task settings and per-trial vocal results, including targets where recorded. A valid file does not prove who made it.", tableName: "VocalFiles")
            if !plan.restoring {
                Text("The JSON file is plaintext. Your Files provider may sync a copy.", tableName: "VocalFiles")
            }
            if !plan.restoring || plan.additions > 0 {
                Toggle(isOn: Binding(get: { grant == plan.id }, set: { value in
                    guard available, review?.id == plan.id else { return }
                    grant = value ? plan.id : nil
                })) {
                    Text(plan.restoring ? "Restore sensitive results to a separate local archive" : "Include sensitive vocal results in this file",
                         tableName: "VocalFiles")
                }.accessibilityIdentifier("voice-grant")
                Button { confirm(plan) } label: {
                    Text(plan.restoring ? "Confirm restore" : "Continue to Files", tableName: "FilesBackup")
                }.disabled(grant != plan.id).accessibilityIdentifier("voice-confirm")
            }
            Button("Cancel", role: .cancel) { if review?.id == plan.id { reset() } }
                .accessibilityIdentifier("voice-cancel")
        }.pitchRow()
    }

    private func ready(_ id: UUID) -> Bool {
        available && ticket == id && review == nil && reader == nil && !exporting && !picking
    }

    private func prepare(_ action: VocalTransfer) {
        do {
            let value = try VocalFileReview(action, history: history, vocals: vocals)
            reset()
            review = value
        } catch { fail(error) }
    }

    private func confirm(_ plan: VocalFileReview) {
        guard available, review?.id == plan.id, grant == plan.id, !exporting else { return }
        do {
            let data = try plan.confirm(grant: grant)
            reset()
            if let data {
                exportLease = data.lease
                document = HistoryReportDocument(content: data.bytes, format: .json)
                exporting = true
            } else { notice = "Restored on this device. Open History to review your records." }
        } catch { fail(error) }
    }

    private func reset() {
        reader?.cancel()
        reader = nil
        review?.cancel()
        review = nil
        grant = nil
        notice = nil
        picking = false
        exporting = false
        document = nil
        exportLease = nil
        ticket = UUID()
    }

    private func fail(_ error: Error) {
        reset()
        switch error {
        case VocalFileIssue.empty: notice = "No completed summaries available."
        case VocalFileIssue.traced: notice = "Rounds with saved traces cannot be transferred or replaced."
        case VocalFileIssue.capacity, ManualError.tooLarge: notice = "Limit of 50 summaries or 256 KiB exceeded. No older results were evicted."
        case VocalFileIssue.stale, ClearIssue.protected, ManualError.conflict:
            notice = "Protected or conflicting IDs, changed storage or active export. Check History before retrying."
        case ManualError.uncertain: history.requireFilesRecovery()
        default: notice = "Cannot verify this file. Choose an unchanged Apple vocal v1 backup."
        }
    }
}

struct RestoredVocalView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var rows: [VocalFileRow]?
    @State private var visible = false
    private var title: Text { Text("Restored Apple vocal summaries", tableName: "LocalClear") }

    var body: some View {
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        List {
            if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if let rows, history.vocalFileScope != nil, phase == .active {
                Text("Imported results only. These summaries do not contribute to training metrics, reports or sync.", tableName: "VocalFiles")
                    .font(.footnote).pitchRow().accessibilityIdentifier("voice-provenance")
                ForEach(rows) { row in
                    DisclosureGroup {
                        if let motion = row.motion.flatMap(VocalControl.Motion.init(rawValue:)) {
                            Text(motion.title)
                        }
                        if let tolerance = row.tolerance, let hold = row.holdMs {
                            Text("±\(tolerance) cents · \(Double(hold) / 1000, format: .number) s")
                        }
                        ForEach(row.trials.indices, id: \.self) { index in
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Trial \(index + 1) of \(row.trials.count)").font(.headline)
                                VocalTrialReadout(item: row.trials[index])
                            }
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(row.mode.fileLabel, tableName: "LocalClear")
                            Text(row.date, format: .dateTime.year().month().day().hour().minute()).font(.caption)
                        }
                    }
                    .accessibilityIdentifier("restored-vocal-" + row.mode.rawValue)
                    .pitchRow().privacySensitive()
                }
            } else {
                Text("Restored vocal summaries cannot be verified. Keep the original backup.", tableName: "VocalFiles").pitchRow()
            }
        }
        .pitchListPage()
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true; reload() }
        .onDisappear { visible = false; rows = nil }
        .onChange(of: phase) { reload() }
        .onChange(of: history.vocalFileScope) { reload() }
        .onChange(of: history.vocalRevision) { reload() }
        .onChange(of: vocals.revision) { reload() }
    }

    private func reload() {
        rows = nil
        guard visible, phase == .active, history.vocalFileScope != nil else { return }
        rows = try? history.restoredVocalRows(vocals: vocals)
    }
}
