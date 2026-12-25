import SwiftUI
import UniformTypeIdentifiers

struct WebExportSelection: Equatable {
    let id = UUID()
    let token: UUID
    let revision: UUID
    var ids: Set<String> = []
    // Freeze the visible IDs at selection entry, including across a time-zone change.
    var visible: Set<String>?

    @MainActor func isCurrent(in history: HistoryStore) -> Bool {
        token == history.webRestoreToken && revision == history.restoreRevision
            && (visible.map { ids.isSubset(of: $0) } ?? true)
    }
}

@MainActor
struct WebExportReview {
    let id = UUID()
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

/// One live authority for the parent and any retained SwiftUI callbacks.
/// Returning to the same rows never restores an earlier confirmation.
@MainActor @Observable
final class WebExportIntent {
    private var allID = UUID()
    private(set) var filterScope = UUID()
    private(set) var selection: WebExportSelection?
    private(set) var review: WebExportReview?
    var scope: UUID { selection?.id ?? allID }

    // One open picker can publish multiple edits. Revoke earlier exports
    // on every edit without invalidating the picker's subsequent changes.
    func changeFilters(in owner: UUID) -> Bool {
        guard filterScope == owner, selection == nil else { return false }
        review = nil
        allID = UUID()
        return true
    }

    func begin(from owner: UUID, history: HistoryStore, visible: Set<String>? = nil) {
        guard scope == owner, selection == nil, let token = history.webRestoreToken else { return }
        review = nil
        filterScope = UUID()
        selection = WebExportSelection(token: token, revision: history.restoreRevision, visible: visible)
    }

    func set(_ id: String, enabled: Bool, in owner: UUID, history: HistoryStore) {
        guard selection?.id == owner, selection?.isCurrent(in: history) == true,
              selection?.visible?.contains(id) != false else { return }
        review = nil
        if enabled { selection?.ids.insert(id) }
        else { selection?.ids.remove(id) }
    }

    func reset() {
        filterScope = UUID()
        review = nil
        selection = nil
        allID = UUID()
    }

    func prepare(in owner: UUID, history: HistoryStore, vocals: VocalHistory) throws {
        guard scope == owner, review == nil else { return }
        review = try WebExportReview(history: history, vocals: vocals, selection: selection)
    }

    func dismiss(_ id: UUID) {
        if review?.id == id { review = nil }
    }

    func confirm(_ plan: WebExportReview, history: HistoryStore, vocals: VocalHistory) throws -> Data? {
        guard review?.id == plan.id, selection == plan.selection else { return nil }
        review = nil
        return try plan.data(history: history, vocals: vocals, includingTraces: plan.traceCount > 0)
    }
}

struct WebSessionExport: View {
    let intent: WebExportIntent

    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @State private var exporting = false
    @State private var document: HistoryReportDocument?
    @State private var failed = false

    private var prompt: Text {
        intent.selection == nil
            ? Text("Save all restored Web rounds as JSON?", tableName: "WebRestore")
            : Text("Save only selected Web rounds as JSON?", tableName: "WebRestore")
    }

    var body: some View {
        let owner = intent.scope
        let selection = intent.selection
        let review = intent.review
        Button {
            guard phase == .active, !exporting else { return }
            do { try intent.prepare(in: owner, history: history, vocals: vocals) }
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
            get: { review != nil && intent.review?.id == review?.id },
            set: { if !$0, let review { intent.dismiss(review.id) } }
        ), presenting: review) { plan in
            Button {
                guard phase == .active, !exporting else { return }
                do {
                    guard let data = try intent.confirm(plan, history: history, vocals: vocals) else { return }
                    document = HistoryReportDocument(content: data, format: .json)
                    exporting = true
                } catch { failed = true }
            } label: {
                if plan.traceCount > 0 { Text("Export with traces", tableName: "WebRestore") }
                else { Text("Continue to Files") }
            }
            Button("Cancel", role: .cancel) { intent.dismiss(plan.id) }
        } message: { plan in
            Text("Rounds to export · \(plan.count). Vocal rounds · \(plan.vocalCount). Pitch traces · \(plan.traceCount). Includes results, capture details and any notes. No settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: "pitchlab-restored-history.json") { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled { failed = true }
        }
        .alert(Text("Cannot export restored rounds. Check the source, size and destination.", tableName: "WebRestore"),
               isPresented: $failed) { Button("OK", role: .cancel) {} }
        .onChange(of: exporting) { if !exporting { document = nil } }
        .onDisappear { if let review { intent.dismiss(review.id) } }
    }
}
