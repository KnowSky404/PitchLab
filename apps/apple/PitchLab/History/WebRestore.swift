import Foundation

extension ManualArchive {
    // Verification must finish even when the invoking task was cancelled.
    // Failure here hides both archives and invalidates the operation token.
    func loadRestoredWeb() throws -> [ExchangeRow] {
        let file = root.appending(path: "manual").appending(path: DirectionExchange.Archive.restored.filename)
        do {
            return try DirectionExchange.decode(DirectionFileInput.verifiedBytes(file, cancellable: false), archive: .restored)
        } catch ManualError.missing {
            return []
        }
    }

    func loadWebSessions() throws -> [WebSession] {
        let file = root.appending(path: "manual").appending(path: WebSessionFile.name)
        do {
            return try WebSessionFile.decode(DirectionFileInput.verifiedBytes(file, cancellable: false))
        } catch ManualError.missing {
            return []
        }
    }
}

/// Only the reviewed, canonical trial sources survive selection. Never retain a URL or settings.
struct WebRestoreSource: Sendable {
    let inspection: WebFileInspection
    let rows: [WebSession]

    static func read(_ url: URL) async throws -> Self {
        try await Self(bytes: DirectionFileInput.selectedBytes(url))
    }

    init(bytes: Data) throws {
        let checked = try WebFileInspection.sessions(bytes)
        inspection = checked.inspection
        rows = checked.rows
    }
}

/// Keep the original Direction-only store readable for old builds. A mixed input
/// is committed to one separate file, even when some of its rows already exist.
enum WebRestoreArchive {
    case direction, sessions

    func validate(_ rows: [WebSession]) throws {
        switch self {
        case .direction: _ = try DirectionExchange.encode(try directions(rows), archive: .restored)
        case .sessions: _ = try WebSessionFile.encode(rows)
        }
    }

    func directions(_ rows: [WebSession]) throws -> [ExchangeRow] {
        try rows.map { item in
            guard case .direction(let row) = item, row.isWeb else { throw ManualError.invalid }
            return row
        }
    }
}

@MainActor
struct WebRestoreReview {
    let id = UUID()
    let newTraces: Int
    let source: WebRestoreSource
    private let archive: WebRestoreArchive
    private let existing: [WebSession]
    private let outside: [ExchangeRow]
    private let next: [WebSession]
    private let token: UUID
    private let revision: UUID
    private let vocals: VocalHistory
    var additions: Int { next.count - existing.count }
    var duplicates: Int { source.rows.count - additions }

    init(source: WebRestoreSource, history: HistoryStore, token: UUID, vocals: VocalHistory) throws {
        self.source = source
        self.token = token
        self.vocals = vocals
        revision = history.restoreRevision
        archive = source.rows.contains(where: \.isVocal) ? .sessions : .direction
        existing = history.sessions(in: archive)
        outside = try history.checkRestore(source.rows, token: token, vocals: vocals)
        let known = Set(outside.map(\.id))
        let index = Dictionary(uniqueKeysWithValues: history.restoredSessions.map { ($0.id, $0) })
        let added = try source.rows.filter { row in
            if let old = index[row.id] {
                guard old == row else { throw ManualError.conflict }
                return false
            }
            return !known.contains(row.id)
        }
        newTraces = added.reduce(0) { $0 + $1.traceCount }
        next = (existing + added).sorted { $0.id < $1.id }
        try archive.validate(next)
    }

    // Called during a provisional Web swap. The target itself still has
    // the old in-memory projection until the file publisher verifies it.
    func checkOtherSources(in history: HistoryStore) throws {
        let keys = Set(source.rows.map(\.id))
        try history.checkFileIDs(keys, vocals: vocals)
        try history.rejectFileOverlap(Array(keys))
        guard try history.transferRows(.exchange) == outside else { throw ManualError.conflict }
    }

    func matchesCurrentSources(in history: HistoryStore) throws -> Bool {
        guard history.restoreRevision == revision else { return false }
        return try history.checkRestore(source.rows, token: token, vocals: vocals) == outside
    }

    func confirm(in history: HistoryStore, allowingTracesFor consent: UUID? = nil,
                 validatePublication: () throws -> Void = {}) throws -> WebRestoreRemoval {
        guard newTraces == 0 || consent == id, additions > 0,
              try matchesCurrentSources(in: history)
        else { throw ManualError.conflict }
        try history.replaceRestoredWeb(next, replacing: existing, in: archive, token: token, revision: revision,
                                       validatePublication: validatePublication)
        return WebRestoreRemoval(before: next, after: existing, in: archive, token: token, revision: history.restoreRevision)
    }
}

@MainActor
struct WebRestoreRemoval {
    private let before: [WebSession]
    private let after: [WebSession]
    private let archive: WebRestoreArchive
    private let token: UUID
    private let revision: UUID

    fileprivate init(before: [WebSession], after: [WebSession], in archive: WebRestoreArchive,
                     token: UUID, revision: UUID) {
        self.before = before
        self.after = after
        self.archive = archive
        self.revision = revision
        self.token = token
    }

    init(row: ExchangeRow, history: HistoryStore) throws {
        try self.init(session: .direction(row), history: history)
    }

    init(session: WebSession, history: HistoryStore) throws {
        guard let token = history.webRestoreToken, history.restoredSessions.contains(session)
        else { throw ManualError.conflict }
        let target: WebRestoreArchive = history.sessions(in: .sessions).contains(session) ? .sessions : .direction
        let before = history.sessions(in: target)
        self.init(before: before, after: before.filter { $0 != session }, in: target,
                  token: token, revision: history.restoreRevision)
    }

    func confirm(in history: HistoryStore) throws {
        try history.replaceRestoredWeb(after, replacing: before, in: archive, token: token, revision: revision)
    }
}

/// Project one verified row on demand. Discard the projection when its source changes.
struct RestoredVocalDetails: Identifiable {
    let id: String
    let tolerance: Int?
    let holdMs: Int?
    let trials: [WebVocalInspection.Response]
    private let token: UUID
    private let revision: UUID

    @MainActor
    init(id: String, history: HistoryStore, vocals: VocalHistory) throws {
        guard let current = history.webRestoreToken,
              let row = history.restoredSessions.first(where: { $0.id == id }),
              case .vocal(let info, let source) = row else { throw ManualError.conflict }
        _ = try history.checkRestore([row], token: current, vocals: vocals)
        self.id = id
        token = current
        revision = history.restoreRevision
        (tolerance, holdMs, trials) = try info.responses(from: source)
    }

    @MainActor
    func isCurrent(in history: HistoryStore) -> Bool {
        token == history.webRestoreToken && revision == history.restoreRevision
    }
}
