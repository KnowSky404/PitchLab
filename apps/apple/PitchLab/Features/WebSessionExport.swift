import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct WebExportReview {
    private let rows: [WebSession]
    private let token: UUID
    private let revision: UUID
    var traceCount: Int { rows.reduce(0) { $0 + $1.traceCount } }
    var count: Int { rows.count }
    var vocalCount: Int { rows.count(where: \.isVocal) }

    init(history: HistoryStore, vocals: VocalHistory) throws {
        rows = history.restoredSessions
        guard let current = history.webRestoreToken, !rows.isEmpty else { throw ManualError.invalid }
        token = current
        revision = history.restoreRevision
        _ = try history.checkRestore(rows, token: token, vocals: vocals)
    }

    func data(history: HistoryStore, vocals: VocalHistory, at date: Date = .now, includingTraces: Bool = false) throws -> Data {
        guard traceCount == 0 || includingTraces, history.restoreRevision == revision, history.restoredSessions == rows,
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { throw ManualError.conflict }
        _ = try history.checkRestore(rows, token: token, vocals: vocals)
        return try WebSessionFile.history(rows, version: version, at: date)
    }
}

struct WebSessionExport: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @State private var review: WebExportReview?
    @State private var exporting = false
    @State private var document: HistoryReportDocument?
    @State private var failed = false

    var body: some View {
        Button {
            guard phase == .active, !exporting else { return }
            do { review = try WebExportReview(history: history, vocals: vocals) }
            catch { failed = true }
        } label: {
            Text("Export restored Web history", tableName: "WebRestore")
        }
        .disabled(exporting)
        .accessibilityIdentifier("web-sessions-export")
        .pitchRow()
        .alert(Text("Save restored Web history as JSON?", tableName: "WebRestore"), isPresented: Binding(
            get: { review != nil }, set: { if !$0 { review = nil } }
        ), presenting: review) { plan in
            Button {
                guard phase == .active, !exporting else { return }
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
            Text("All restored rounds · \(plan.count). Vocal rounds · \(plan.vocalCount). Pitch traces · \(plan.traceCount). Includes results, capture details and any notes. No settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "pitchlab-restored-history.json") { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled { failed = true }
        }
        .alert(Text("Cannot export restored rounds. Check the source, size and destination.", tableName: "WebRestore"),
               isPresented: $failed) { Button("OK", role: .cancel) {} }
        .onChange(of: exporting) { if !exporting { document = nil } }
        .onChange(of: phase) { if phase != .active { review = nil } }
        .onDisappear { review = nil }
    }
}
