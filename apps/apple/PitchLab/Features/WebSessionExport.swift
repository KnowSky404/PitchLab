import SwiftUI
import UniformTypeIdentifiers

struct WebExportSelection: Equatable {
    let token: UUID
    let revision: UUID
    var ids: Set<String> = []

    @MainActor func isCurrent(in history: HistoryStore) -> Bool {
        token == history.webRestoreToken && revision == history.restoreRevision
    }
}

@MainActor
struct WebExportReview {
    private let archive: [WebSession]
    private let rows: [WebSession]
    let selection: WebExportSelection?
    private let token: UUID
    private let revision: UUID
    var traceCount: Int { rows.reduce(0) { $0 + $1.traceCount } }
    var count: Int { rows.count }
    var vocalCount: Int { rows.count(where: \.isVocal) }

    init(history: HistoryStore, vocals: VocalHistory, selection: WebExportSelection? = nil) throws {
        let all = history.restoredSessions
        guard let current = history.webRestoreToken, !all.isEmpty else { throw ManualError.invalid }
        token = current
        revision = history.restoreRevision
        archive = all
        self.selection = selection
        if let selection {
            guard selection.isCurrent(in: history), !selection.ids.isEmpty else { throw ManualError.conflict }
            rows = all.filter { selection.ids.contains($0.id) }
            guard rows.count == selection.ids.count else { throw ManualError.conflict }
        } else {
            rows = all
        }
        _ = try history.checkRestore(all, token: token, vocals: vocals)
    }

    func data(history: HistoryStore, vocals: VocalHistory, at date: Date = .now, includingTraces: Bool = false) throws -> Data {
        guard traceCount == 0 || includingTraces, history.restoreRevision == revision, history.restoredSessions == archive,
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { throw ManualError.conflict }
        _ = try history.checkRestore(archive, token: token, vocals: vocals)
        return try WebSessionFile.history(rows, version: version, at: date)
    }
}

struct WebSessionExport: View {
    let selection: WebExportSelection?

    init(selection: WebExportSelection? = nil) {
        self.selection = selection
    }

    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @State private var review: WebExportReview?
    @State private var exporting = false
    @State private var document: HistoryReportDocument?
    @State private var failed = false

    private var prompt: Text {
        selection == nil
            ? Text("Save all restored Web rounds as JSON?", tableName: "WebRestore")
            : Text("Save only selected Web rounds as JSON?", tableName: "WebRestore")
    }

    var body: some View {
        Button {
            guard phase == .active, !exporting else { return }
            do { review = try WebExportReview(history: history, vocals: vocals, selection: selection) }
            catch { failed = true }
        } label: {
            if let selection {
                Text("Export selected rounds · \(selection.ids.count)", tableName: "WebRestore")
            } else {
                Text("Export restored Web history", tableName: "WebRestore")
            }
        }
        .disabled(exporting || selection?.ids.isEmpty == true)
        .accessibilityIdentifier("web-sessions-export")
        .pitchRow()
        .alert(prompt, isPresented: Binding(
            get: { review != nil }, set: { if !$0 { review = nil } }
        ), presenting: review) { plan in
            Button {
                guard phase == .active, !exporting, plan.selection == selection else { return }
                do {
                    let data = try plan.data(history: history, vocals: vocals, includingTraces: plan.traceCount > 0)
                    document = HistoryReportDocument(content: data, format: .json)
                    exporting = true
                } catch { failed = true }
            } label: {
                if plan.traceCount > 0 { Text("Export with traces", tableName: "WebRestore") }
                else { Text("Continue to Files") }
            }
            Button("Cancel", role: .cancel) {}
        } message: { plan in
            Text("Rounds to export · \(plan.count). Vocal rounds · \(plan.vocalCount). Pitch traces · \(plan.traceCount). Includes results, capture details and any notes. No settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "pitchlab-restored-history.json") { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled { failed = true }
        }
        .alert(Text("Cannot export restored rounds. Check the source, size and destination.", tableName: "WebRestore"),
               isPresented: $failed) { Button("OK", role: .cancel) {} }
        .onChange(of: selection) { review = nil }
        .onChange(of: history.webRestoreToken) { review = nil }
        .onChange(of: history.restoreRevision) { review = nil }
        .onChange(of: exporting) { if !exporting { document = nil } }
        .onChange(of: phase) { if phase != .active { review = nil } }
        .onDisappear { review = nil }
    }
}
