import PitchLabCore
import SwiftUI
import UniformTypeIdentifiers

private func fileText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "ComparisonFiles") }

struct ComparisonFilesLink: View {
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        let title = fileText("Comparison records")
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        NavigationLink {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader) }
                    ComparisonPanel()
                }
                .frame(maxWidth: 620, alignment: .leading).padding(20).frame(maxWidth: .infinity)
            }
            .pitchPage()
            .navigationTitle(top ? Text(verbatim: "") : title)
            .navigationBarTitleDisplayMode(.inline)
        } label: {
            Label { title } icon: { Image(systemName: "tray.full") }.frame(minHeight: 44)
        }
        .accessibilityIdentifier("comparison-files")
    }
}

struct ComparisonPanel: View {
    typealias Row = ComparisonRecord
    typealias Action = ComparisonAccess.Action
    var result: Row?
    @Environment(\.scenePhase) private var phase
    @AppStorage("volume") private var volume = 0.35
    @State private var access = ComparisonAccess()
    @State private var visible = false
    @State private var importing = false
    @State private var exporting = false
    private var active: Bool { visible && phase == .active }

    var body: some View {
        let ticket = access.token
        VStack(alignment: .leading, spacing: 14) {
            if let result {
                fileText("Keep this result").font(.headline)
                DisclosureGroup { descriptor(result) } label: { fileText("Record details").frame(minHeight: 44) }
            }
            fileText("Separate on this device. Includes times, answers, replays and generated tone settings. No recordings or sync.")
                .foregroundStyle(Color.pitchMuted)
            Toggle(isOn: Binding(get: { access.allowed }, set: { enabled in
                if active { access.consent(enabled, volume: volume, from: ticket) }
            })) {
                fileText("Allow local access for this review")
            }
            .frame(minHeight: 44).accessibilityIdentifier("records-grant")
            if let message = access.notice {
                notice(message).font(.headline).accessibilityIdentifier("records-notice")
            }
            if access.busy {
                ProgressView { fileText("Checking records…") }
            } else if let plan = access.plan {
                preview(plan, ticket)
            } else if access.snapshot == nil {
                button(result == nil ? "Read comparisons" : "Preview save", "read", primary: true) {
                    access.read(save: result, from: ticket, volume: volume)
                }.disabled(!access.allowed)
            } else if result == nil {
                records(ticket)
            }
        }
        .disabled(!active || access.picking || access.document != nil)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json], allowsMultipleSelection: false) { outcome in
            guard active, access.token == ticket else { return }
            guard case .success(let urls) = outcome, urls.count == 1 else { access.revoke(.invalid); return }
            access.picked(urls[0], from: ticket, volume: volume)
        } onCancellation: {
            if access.token == ticket { access.revoke() }
        }
        .fileExporter(isPresented: $exporting, document: access.document, contentType: .json,
                      defaultFilename: "pitchlab-comparisons.json") { outcome in
            if case .failure = outcome { access.finishExport(from: ticket, failed: true) }
            else { access.finishExport(from: ticket, failed: false) }
        }
        .onChange(of: exporting) {
            if !exporting { access.finishExport(from: ticket, failed: false) }
        }
        .onChange(of: access.picking) { importing = access.picking }
        .onChange(of: access.document != nil) { exporting = access.document != nil }
        .onAppear { visible = true }
        .onDisappear { visible = false; access.revoke() }
        .onChange(of: phase) { if phase != .active { access.revoke() } }
        .onChange(of: volume) { access.revoke() }
        .onChange(of: access.library.revision) { access.invalidateIfChanged(volume: volume) }
    }

    private func notice(_ value: ComparisonAccess.Notice) -> Text {
        switch value {
        case .present: fileText("Already stored. Nothing added.")
        case .saved: fileText("Saved on this device.")
        case .updated: fileText("Records updated. Allow access and read again to check.")
        case .invalid: fileText("Could not verify this file or storage. Keep the original v1 comparison file and try again.")
        case .capacity: fileText("Too large. Limit 256 blocks, 64 KiB each and 2 MiB total. Nothing evicted.")
        case .conflict: fileText("Changed records or conflicting IDs. Read again before retrying.")
        case .uncertain: fileText("Write could not be verified. Check storage before retrying.")
        case .destination: fileText("Check the file destination before trying again.")
        }
    }

    private func button(_ title: LocalizedStringKey, _ id: String, primary: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button {
            if active { action() }
        } label: {
            fileText(title).font(.headline).frame(maxWidth: .infinity, minHeight: 32)
        }.buttonStyle(PitchActionStyle(role: primary ? .primary : .secondary))
            .accessibilityIdentifier("records-" + id)
    }

    private func exercise(_ value: ComparisonRound.Exercise) -> Text {
        switch value {
        case .gain: fileText("Digital amplitude")
        case .pitch(let d): Text("\(fileText("Pitch")) · \(d.rawValue) \(fileText("cents"))")
        }
    }

    private func mode(_ value: ComparisonRound.Mode) -> Text {
        value == .practice ? fileText("Practice") : fileText("Assessment")
    }

    @ViewBuilder private func descriptor(_ row: Row) -> some View {
        Text("\(exercise(row.exercise)) · v1 · \(mode(row.mode))").font(.headline)
        Text("\(fileText("Master volume")) \(row.volume)% · \(String(row.sampleRateHz)) Hz")
        Text(verbatim: row.startedAt + " → " + row.endedAt)
        Text("\(row.durationMs, format: .number.precision(.fractionLength(1))) ms · \(fileText("Writer")) \(row.appVersion)")
        Text(verbatim: row.id).font(.footnote.monospaced()).foregroundStyle(Color.pitchMuted)
    }

    @ViewBuilder private func preview(_ plan: ComparisonLibrary.Plan, _ ticket: UUID) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            switch plan.change {
            case .save(let record):
                fileText("Save this completed block?").font(.headline)
                descriptor(record)
            case .restore(let records):
                fileText("Import comparison records?").font(.headline)
                Text("\(fileText("New blocks")) · \(plan.count)").accessibilityIdentifier("records-new")
                Text("\(fileText("Already stored")) · \(plan.duplicates)")
                DisclosureGroup { ForEach(records) { row in descriptor(row); Divider() } }
                    label: { fileText("File contents").frame(minHeight: 44) }
            case .delete(let id):
                fileText("Delete this comparison from this device?").font(.headline)
                if let row = access.rows.first(where: { $0.id == id }) { descriptor(row) }
            case .clear:
                fileText("Clear all local comparisons, including hidden blocks? This cannot be undone.")
                    .font(.headline)
                Text("\(fileText("Blocks")) · \(plan.count)")
            case .export(let ids):
                Text("\(fileText("Export blocks")) · \(plan.count)").font(.headline)
                fileText("Plain JSON includes timing and answers. Your Files provider may sync a copy. Check the destination yourself.")
                DisclosureGroup {
                    ForEach(access.rows.filter { ids.contains($0.id) }) { row in descriptor(row); Divider() }
                } label: { fileText("File contents").frame(minHeight: 44) }
            }
            button(confirmation(plan.change), "confirm", primary: true) {
                access.confirm(plan.id, from: ticket, volume: volume)
            }
            button("Cancel", "cancel") { access.send(.cancel, from: ticket, volume: volume) }
        }.padding(14).pitchPanel()
    }

    private func confirmation(_ change: ComparisonLibrary.Change) -> LocalizedStringKey {
        switch change {
        case .save: "Confirm save"
        case .restore: "Confirm import"
        case .export: "Continue to Files"
        case .clear: "Confirm clear"
        case .delete: "Confirm deletion"
        }
    }

    @ViewBuilder private func records(_ ticket: UUID) -> some View {
        let send: (Action) -> Void = { action in
            if active { access.send(action, from: ticket, volume: volume) }
        }
        let rows = access.visible
        Text("\(fileText("Blocks")) · \(access.rows.count) · \(fileText("Selected")) · \(access.selection.count)")
            .font(.headline).accessibilityIdentifier("records-total")
        button("Import from Files", "import") { send(.pick) }
        if !access.rows.isEmpty {
            button("Export all, including hidden blocks", "all") { send(.exportAll) }
            button("Export selected", "selected") { send(.exportSelection) }.disabled(access.selection.isEmpty)
            button("Clear all comparisons", "clear") { send(.clear) }
            Picker(selection: Binding(get: { access.exercise }, set: { send(.filter($0, access.mode)) })) {
                fileText("All exercises").tag(nil as ComparisonRound.Exercise?)
                fileText("Digital amplitude").tag(ComparisonRound.Exercise.gain)
                ForEach(ComparisonRound.Difference.allCases, id: \.self) { d in
                    exercise(.pitch(d)).tag(ComparisonRound.Exercise.pitch(d))
                }
            } label: { fileText("Exercise") }.accessibilityIdentifier("records-task")
            Picker(selection: Binding(get: { access.mode }, set: { send(.filter(access.exercise, $0)) })) {
                fileText("Both modes").tag(nil as ComparisonRound.Mode?)
                fileText("Practice").tag(ComparisonRound.Mode.practice)
                fileText("Assessment").tag(ComparisonRound.Mode.assessment)
            } label: { fileText("Mode") }.accessibilityIdentifier("records-mode")
            fileText("Accuracy and descriptive 95% Wilson limits per block. Uniform guessing gives 50%. A single tone may give clues. No hearing threshold or acoustic calibration.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
        if rows.isEmpty { fileText("No comparisons in this view.") }
        LazyVStack(alignment: .leading, spacing: 16) {
            ForEach(rows) { row in
                let stat = row.report[0]
                let pct = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(1))
                VStack(alignment: .leading, spacing: 10) {
                    descriptor(row)
                    Text("\(stat.correct)/\(stat.count) · \(stat.accuracy, format: pct) · \(stat.low, format: pct)–\(stat.high, format: pct)")
                        .font(.headline).monospacedDigit()
                    Toggle(isOn: Binding(get: { access.selection.contains(row.id) }, set: { send(.select(row.id, $0)) })) {
                        fileText("Select for export")
                    }.frame(minHeight: 44).accessibilityIdentifier("records-select-" + row.id)
                    button("Delete this comparison", "delete-" + row.id) { send(.delete(row.id)) }
                }.padding(16).pitchPanel()
            }
        }
    }
}
