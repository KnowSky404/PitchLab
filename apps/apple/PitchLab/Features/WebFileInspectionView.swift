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
    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }

    private func resultTitle(_ format: WebFileInspection.Format) -> Text {
        switch format {
        case .backupV1: Text("Web v1 backup with settings", tableName: "WebInspection")
        case .backupV2: Text("Web v2 backup with settings", tableName: "WebInspection")
        case .historyV2: Text("Web v2 history export", tableName: "WebInspection")
        case .historyV1: Text("Web v1 history export", tableName: "WebInspection")
        }
    }

    private func settingsPreview(_ settings: WebFileInspection.Settings) -> some View {
        Section {
            LabeledContent("Appearance") {
                switch settings.theme {
                case .system: Text("Match system")
                case .light: Text("Light")
                case .dark: Text("Dark")
                }
            }
            .accessibilityIdentifier("web-preview-theme")
            LabeledContent {
                Text(Double(settings.volume) / 100, format: .percent)
            } label: {
                Text("Web volume", tableName: "WebInspection")
            }
            .accessibilityIdentifier("web-preview-volume")
            LabeledContent {
                Text("\(settings.difficulty) cents")
            } label: {
                Text("Default practice difficulty", tableName: "DirectionPractice")
            }
            .accessibilityIdentifier("web-preview-difficulty")
            LabeledContent("Show solfège") {
                Text(settings.solfege ? "On" : "Off", tableName: "WebInspection")
            }
            .accessibilityIdentifier("web-preview-solfege")
            LabeledContent {
                Text(Double(settings.target) / 100, format: .percent)
            } label: {
                Text("Practice goal", tableName: "DirectionPractice")
            }
            .accessibilityIdentifier("web-preview-goal")
        } header: {
            Text("Settings in this Web backup", tableName: "WebInspection")
        } footer: {
            Text("These values stay in the preview. The same volume setting can sound different on another device.", tableName: "WebInspection")
        }
        .pitchRow()
    }

    var body: some View {
        let title = Text("Check Web file", tableName: "WebInspection")
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            Text("Check a Web backup or history export. Supports completed Pitch Direction rounds and completed vocal sessions without traces or condition notes. Nothing is imported.", tableName: "WebInspection")
                .pitchRow()
            Text("Choose a local copy. A Files provider may download the selected document.", tableName: "WebInspection")
                .font(.subheadline).foregroundStyle(Color.pitchMuted).pitchRow()
            if let result {
                Section {
                    resultTitle(result.format)
                        .font(.headline)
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
                        Text("Vocal records are counted only. Use Web to view results.", tableName: "WebInspection")
                    }
                    Text("The separate exchange only transfers completed Pitch Direction rounds.", tableName: "WebInspection")
                }
                .pitchRow()
            } else if failed {
                Text("Cannot verify the entire file. Choose an original Web v1 or v2 file up to 950,000 bytes with no skipped records. Use Web for partial sessions, traces or condition notes.", tableName: "WebInspection")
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
            if let preferences = result?.preferences {
                settingsPreview(preferences)
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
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
        result = nil
    }
}
