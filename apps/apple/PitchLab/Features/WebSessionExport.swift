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
    enum Format {
        case json, sessions, trials, markdown

        var filename: String {
            switch self {
            case .json: "pitchlab-restored-history.json"
            case .sessions: "pitchlab-sessions.csv"
            case .trials: "pitchlab-trials.csv"
            case .markdown: "pitchlab-analysis.md"
            }
        }

        var documentFormat: HistoryReportFormat {
            switch self {
            case .json: .json
            case .sessions, .trials: .csv
            case .markdown: .markdown
            }
        }
    }
    let format: Format
    let id = UUID()
    private let archive: [WebSession]
    private let rows: [WebSession]
    let selection: WebExportSelection?
    private let token: UUID
    private let revision: UUID
    var traceCount: Int { rows.reduce(0) { $0 + $1.traceCount } }
    var count: Int { rows.count }
    var vocalCount: Int { rows.count(where: \.isVocal) }

    init(history: HistoryStore, vocals: VocalHistory, selection: WebExportSelection? = nil,
         format: Format = .json) throws {
        guard format == .json || selection?.visible != nil else { throw ManualError.conflict }
        self.format = format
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

    func data(history: HistoryStore, vocals: VocalHistory, at date: Date = .now, includingTraces: Bool = false,
              locale: Locale = Locale(identifier: "zh-Hans")) throws -> Data {
        guard format != .json || traceCount == 0 || includingTraces, history.restoreRevision == revision, history.restoredSessions == archive,
              let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        else { throw ManualError.conflict }
        _ = try history.checkRestore(archive, token: token, vocals: vocals)
        // Re-validate the exact sources before projecting any field into a report.
        let json = try WebSessionFile.history(rows, version: version, at: date)
        if format == .json { return json }
        let ordered = rows.sorted { $0.start > $1.start }
        if format == .markdown { return try WebHistoryMarkdown(locale: locale).encode(ordered) }
        return try WebHistoryCSV.encode(ordered, trials: format == .trials)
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

    /// Bulk actions belong to the exact rendered selection, never to a later filter or archive.
    func toggleAll(in rendered: WebExportSelection, history: HistoryStore) {
        guard review == nil, selection == rendered, rendered.isCurrent(in: history),
              let visible = rendered.visible, !visible.isEmpty,
              visible.isSubset(of: Set(history.restoredSessions.map(\.id))) else { return }
        // Rotate the owner so queued row toggles and export actions cannot change the new set.
        selection = WebExportSelection(token: rendered.token, revision: rendered.revision,
                                       ids: rendered.ids == visible ? [] : visible, visible: visible)
    }

    func reset() {
        filterScope = UUID()
        review = nil
        selection = nil
        allID = UUID()
    }

    func prepare(in owner: UUID, history: HistoryStore, vocals: VocalHistory,
                 format: WebExportReview.Format = .json) throws {
        guard scope == owner, review == nil else { return }
        review = try WebExportReview(history: history, vocals: vocals, selection: selection, format: format)
    }

    func dismiss(_ id: UUID) {
        if review?.id == id { review = nil }
    }

    func confirm(_ plan: WebExportReview, history: HistoryStore, vocals: VocalHistory,
                 locale: Locale = Locale(identifier: "zh-Hans")) throws -> Data? {
        guard review?.id == plan.id, selection == plan.selection else { return nil }
        review = nil
        return try plan.data(history: history, vocals: vocals, includingTraces: plan.format == .json && plan.traceCount > 0, locale: locale)
    }
}

struct WebSessionExport: View {
    let intent: WebExportIntent

    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.locale) private var locale
    @State private var exporting = false
    @State private var webLease: HistoryStore.WebExportLease?
    @State private var document: HistoryReportDocument?
    @State private var failed = false

    @State private var filename = ""

    private var prompt: Text {
        if intent.review?.format == .sessions { return Text("Save session CSV?", tableName: "WebRestore") }
        if intent.review?.format == .trials { return Text("Save trial CSV?", tableName: "WebRestore") }
        if intent.review?.format == .markdown { return Text("Save Markdown analysis?", tableName: "WebReport") }
        return intent.selection == nil
            ? Text("Save all restored Web rounds as JSON?", tableName: "WebRestore")
            : Text("Save only selected Web rounds as JSON?", tableName: "WebRestore")
    }

    var body: some View {
        let owner = intent.scope
        let selection = intent.selection
        let review = intent.review
        if let selection, let visible = selection.visible, !visible.isEmpty {
            Button {
                guard phase == .active, !exporting else { return }
                intent.toggleAll(in: selection, history: history)
            } label: {
                if selection.ids == visible {
                    Text("Deselect all rounds", tableName: "WebRestore")
                } else {
                    Text("Select all matching rounds · \(visible.count)", tableName: "WebRestore")
                }
            }
            .disabled(exporting || review != nil)
            .accessibilityIdentifier("web-select-matching")
            .pitchRow()
        }
        Section {
            Button {
                prepare(.json, owner: owner)
            } label: {
                if let selection {
                    Text("Export selected rounds · \(selection.ids.count)", tableName: "WebRestore")
                } else {
                    Text("Export restored Web history", tableName: "WebRestore")
                }
            }
            .accessibilityIdentifier("web-sessions-export")
            if let selection {
                Menu {
                    Button("Session CSV") {
                        guard selection == intent.selection else { return }
                        prepare(.sessions, owner: owner)
                    }
                    Button("Trial CSV") {
                        guard selection == intent.selection else { return }
                        prepare(.trials, owner: owner)
                    }
                } label: {
                    Text("Selected rounds as CSV · \(selection.ids.count)", tableName: "WebRestore")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("web-csv-export")
                Button {
                    guard selection == intent.selection else { return }
                    prepare(.markdown, owner: owner)
                } label: {
                    Text("Selected rounds as Markdown · \(selection.ids.count)", tableName: "WebReport")
                }
                .accessibilityIdentifier("web-markdown-export")
            }
        }
        .disabled(exporting || selection?.ids.isEmpty == true)
        .pitchRow()
        .alert(prompt, isPresented: Binding(
            get: { review != nil && intent.review?.id == review?.id },
            set: { if !$0, let review { intent.dismiss(review.id) } }
        ), presenting: review) { plan in
            Button {
                guard phase == .active, !exporting else { return }
                do {
                    guard let data = try intent.confirm(plan, history: history, vocals: vocals, locale: locale) else { return }
                    webLease = try history.beginWebExport()
                    filename = plan.format.filename
                    document = HistoryReportDocument(content: data, format: plan.format.documentFormat)
                    exporting = true
                } catch { failed = true }
            } label: {
                if plan.format == .json && plan.traceCount > 0 { Text("Export with traces", tableName: "WebRestore") }
                else { Text("Continue to Files") }
            }
            Button("Cancel", role: .cancel) { intent.dismiss(plan.id) }
        } message: { plan in
            switch plan.format {
            case .json:
                Text("Rounds to export · \(plan.count). Vocal rounds · \(plan.vocalCount). Pitch traces · \(plan.traceCount). Includes results, capture details and any notes. No settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
            case .markdown:
                Text("Rounds · \(plan.count). Includes dates, grouped results, settings for each exercise, capture details and any notes. No session IDs, pitch traces, preferences or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebReport")
            case .sessions:
                Text("Rounds · \(plan.count). Includes IDs, results, protocols, capture details and any notes. No pitch traces, settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
            case .trials:
                Text("Rounds · \(plan.count). Includes IDs, answers and trial measurements. No pitch traces, notes, settings or audio. Your Files provider may sync this plaintext copy. Anyone with access can read it.", tableName: "WebRestore")
            }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: document?.format.contentType ?? .json,
                      defaultFilename: filename) { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled { failed = true }
        }
        .alert(Text("Cannot export restored rounds. Check the source, size and destination.", tableName: "WebRestore"),
               isPresented: $failed) { Button("OK", role: .cancel) {} }
        .onChange(of: exporting) {
            if !exporting {
                document = nil
                webLease = nil
            }
        }
        .onDisappear {
            if let review { intent.dismiss(review.id) }
            exporting = false
            document = nil
            webLease = nil
        }
    }

    private func prepare(_ format: WebExportReview.Format, owner: UUID) {
        guard phase == .active, !exporting else { return }
        do { try intent.prepare(in: owner, history: history, vocals: vocals, format: format) }
        catch { failed = true }
    }
}
