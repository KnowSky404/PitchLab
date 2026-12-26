import SwiftUI
import UniformTypeIdentifiers

struct WebFileInspectionView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var picking = false
    @State private var request: UUID?
    @State private var reading: Task<Void, Never>?
    @State private var result: WebFileInspection?
    @State private var failed = false
    @State private var review: WebPreferenceReview?
    @State private var confirming = false
    @State private var receipt: WebPreferenceReview.Receipt?
    @State private var stale = false
    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }

    private func resultTitle(_ format: WebFileInspection.Format) -> Text {
        switch format {
        case .backupV1: Text("Web v1 backup with settings", tableName: "WebInspection")
        case .backupV2: Text("Web v2 backup with settings", tableName: "WebInspection")
        case .historyV2: Text("Web v2 history export", tableName: "WebInspection")
        case .historyV1: Text("Web v1 history export", tableName: "WebInspection")
        }
    }

    private func name(_ field: WebPreferenceReview.Field) -> Text {
        switch field {
        case .theme: Text("Appearance")
        case .volume: Text("Reference tone level")
        case .difficulty: Text("Default practice difficulty", tableName: "DirectionPractice")
        case .solfege: Text("Show solfège")
        case .goal: Text("Practice goal", tableName: "DirectionPractice")
        }
    }

    private func value(_ field: WebPreferenceReview.Field, in settings: WebFileInspection.Settings,
                       current: WebPreferenceReview.Values? = nil) -> Text {
        switch field {
        case .theme:
            if let current { return Text(current.theme.title) }
            switch settings.theme {
            case .system: return Text("Match system")
            case .light: return Text("Light")
            case .dark: return Text("Dark")
            }
        case .volume: return Text(current?.volume ?? (Double(settings.volume) / 100), format: .percent)
        case .difficulty: return Text("\(current?.difficulty ?? settings.difficulty) cents")
        case .solfege: return Text((current?.solfege ?? settings.solfege) ? "On" : "Off", tableName: "WebInspection")
        case .goal: return Text(Double(current?.goal ?? settings.target) / 100, format: .percent)
        }
    }

    private func settingsPreview(_ settings: WebFileInspection.Settings) -> some View {
        Section {
            ForEach(WebPreferenceReview.Field.allCases, id: \.self) { field in
                LabeledContent {
                    value(field, in: settings)
                } label: {
                    if field == .volume { Text("Web volume", tableName: "WebInspection") }
                    else { name(field) }
                }
                .accessibilityIdentifier("web-preview-\(field.rawValue)")
            }
            if let receipt {
                Text("Selected settings applied to this device.", tableName: "WebInspection")
                    .accessibilityIdentifier("web-settings-applied")
                Button {
                    guard phase == .active, self.receipt != nil else { return }
                    stale = !receipt.undo(in: .device)
                    self.receipt = nil
                } label: {
                    Text("Undo settings changes", tableName: "WebInspection")
                }
                .accessibilityIdentifier("web-settings-undo")
            } else {
                if stale {
                    Text("Could not verify the changes. Check your device settings and review again.", tableName: "WebInspection")
                }
                Button {
                    stale = false
                    review = WebPreferenceReview(settings, in: .standard)
                } label: {
                    Text("Review changes to this device", tableName: "WebInspection")
                }
                .accessibilityIdentifier("web-settings-review")
            }
        } header: {
            Text("Settings in this Web backup", tableName: "WebInspection")
        } footer: {
            Text("Only confirmed changes apply. The same volume setting can sound different on another device.", tableName: "WebInspection")
        }
        .pitchRow()
    }

    private func settingsReview(_ plan: WebPreferenceReview) -> some View {
        Section {
            if plan.available.isEmpty {
                Text("All supported settings already match.", tableName: "WebInspection")
            }
            ForEach(plan.available, id: \.self) { field in
                Toggle(isOn: Binding(
                    get: { review?.selected.contains(field) == true },
                    set: { enabled in
                        guard review?.id == plan.id, !confirming else { return }
                        if enabled { review?.selected.insert(field) }
                        else { review?.selected.remove(field) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 4) {
                        name(field)
                        Text("Current · \(value(field, in: plan.source, current: plan.current))", tableName: "WebInspection")
                            .font(.subheadline).foregroundStyle(Color.pitchMuted)
                        Text("Web · \(value(field, in: plan.source))", tableName: "WebInspection")
                            .font(.subheadline)
                    }
                }
                .accessibilityIdentifier("web-change-\(field.rawValue)")
            }
            if plan.available.contains(.volume) {
                Text("Equal percentages can sound different. Start with low device volume.", tableName: "WebInspection")
            }
            if !plan.available.isEmpty {
                Button {
                    confirming = true
                } label: {
                    Text("Apply selected settings", tableName: "WebInspection")
                }
                .disabled(plan.selected.isEmpty)
                .accessibilityIdentifier("web-settings-apply")
            }
            Button("Cancel", role: .cancel) { review = nil }
                .accessibilityIdentifier("web-settings-cancel")
        } header: {
            Text("Choose changes for this device", tableName: "WebInspection")
        } footer: {
            Text("Only differences are shown. You can undo before leaving, backgrounding or choosing another file.", tableName: "WebInspection")
        }
        .pitchRow()
    }

    var body: some View {
        let title = Text("Check Web file", tableName: "WebInspection")
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            Text("Check a Web backup or history export without changing this device. You can recover settings from backups with interrupted Pitch Direction rounds.", tableName: "WebInspection")
                .pitchRow()
            Text("Choose a local copy. A Files provider may download the selected document.", tableName: "WebInspection")
                .font(.subheadline).foregroundStyle(Color.pitchMuted).pitchRow()
            if let result {
                Section {
                    resultTitle(result.format)
                        .font(.headline)
                    if result.hasInterruptedDirection {
                        Text("Settings only. This backup contains unfinished, abandoned or invalid Pitch Direction rounds. No rounds or answers will be saved. Keep the original file for Web.", tableName: "WebInspection")
                            .accessibilityIdentifier("web-check-settings-only")
                    } else {
                        Text("Practice sessions · \(result.practices)", tableName: "WebInspection")
                            .accessibilityIdentifier("web-check-practice")
                        Text("Assessments · \(result.assessments)", tableName: "WebInspection")
                        if result.controls + result.matches > 0 {
                            let direction = result.practices + result.assessments - result.controls - result.matches
                            Text("Pitch Direction · \(direction)", tableName: "WebInspection")
                            Text("Pitch Control · \(result.controls)", tableName: "WebInspection")
                                .accessibilityIdentifier("web-check-control")
                            Text("Vocal Pitch Matching · \(result.matches)", tableName: "WebInspection")
                                .accessibilityIdentifier("web-check-matching")
                            Text("This check only counts vocal rounds. Use Restore Web rounds to save and review them.", tableName: "WebInspection")
                        }
                        Text("The separate exchange only transfers completed Pitch Direction rounds.", tableName: "WebInspection")
                    }
                }
                .pitchRow()
            } else if failed {
                Text("Cannot verify the entire file. Choose an original Web v1 or v2 file up to 950,000 bytes with no skipped records. Use Web for partial sessions.", tableName: "WebInspection")
                    .accessibilityIdentifier("web-check-failed")
                    .pitchRow()
            }
            if reading != nil {
                ProgressView().pitchRow()
                Button("Cancel", role: .cancel) { clear() }.pitchRow()
            } else {
                Button {
                    clear()
                    request = UUID()
                    picking = true
                } label: {
                    Text("Choose Web JSON", tableName: "WebInspection")
                }
                .accessibilityIdentifier("web-check-open")
                .pitchRow()
            }
            if let review {
                settingsReview(review)
            } else if let preferences = result?.preferences {
                settingsPreview(preferences)
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .alert(Text("Apply selected settings to this device?", tableName: "WebInspection"),
               isPresented: $confirming, presenting: review) { plan in
            Button {
                guard phase == .active, review == plan, result?.preferences == plan.source else { return }
                receipt = plan.apply(in: .device)
                stale = receipt == nil
                review = nil
            } label: {
                Text("Apply changes", tableName: "WebInspection")
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This replaces only the selected preferences. History and sync settings stay unchanged.", tableName: "WebInspection")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { selection in
            guard let ticket = request, phase == .active, reading == nil else { return }
            guard case let .success(url) = selection else { clear(); failed = true; return }
            reading = Task {
                let checked = try? await WebFileInspection.inspect(url)
                guard request == ticket, !Task.isCancelled, phase == .active else { return }
                request = nil
                result = checked
                failed = checked == nil
                reading = nil
            }
        }
        .onChange(of: phase) { if phase != .active { clear() } }
        .onDisappear { clear() }
    }

    private func clear() {
        request = nil
        reading?.cancel()
        reading = nil
        picking = false
        failed = false
        confirming = false
        review = nil
        receipt = nil
        stale = false
        result = nil
    }
}
