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

    var body: some View {
        let title = Text("Check Web file", tableName: "WebInspection")
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            Text("Check a Web v1 backup or history export containing only completed Pitch Direction sessions. Nothing is imported and settings stay unchanged.", tableName: "WebInspection")
                .pitchRow()
            Text("Choose a local copy. A Files provider may download the selected document.", tableName: "WebInspection")
                .font(.subheadline).foregroundStyle(Color.pitchMuted).pitchRow()
            if let result {
                Section {
                    Text(result.includesSettings ? "Web v1 backup with settings" : "Web v1 history export", tableName: "WebInspection")
                        .font(.headline)
                    Text("Practice sessions · \(result.practices)", tableName: "WebInspection")
                        .accessibilityIdentifier("web-check-practice")
                    Text("Assessments · \(result.assessments)", tableName: "WebInspection")
                    Text("To transfer completed sessions, use the separate Pitch Direction exchange file.", tableName: "WebInspection")
                }
                .pitchRow()
            } else if failed {
                Text("Cannot verify this file. Only standard Web v1 files up to 950,000 bytes with completed Direction sessions and no skipped records are supported. Vocal, partial and newer records require Web.", tableName: "WebInspection")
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
