import Foundation

extension ManualArchive {
    func loadRestoredWeb() throws -> [ExchangeRow] {
        let file = root.appending(path: "manual").appending(path: DirectionExchange.Archive.restored.filename)
        do {
            return try DirectionExchange.decode(DirectionFileInput.verifiedBytes(file), archive: .restored)
        } catch ManualError.missing {
            return []
        }
    }
}

/// Only the reviewed, canonical trial sources survive selection. Never retain a URL or settings.
struct WebRestoreSource: Sendable {
    let inspection: WebFileInspection
    let rows: [ExchangeRow]

    static func read(_ url: URL) async throws -> Self {
        try await Self(bytes: DirectionFileInput.selectedBytes(url))
    }

    init(bytes: Data) throws {
        let checked = try WebFileInspection.parse(bytes)
        guard checked.inspection.format != .historyV1, !checked.rows.isEmpty else { throw ManualError.invalid }
        inspection = checked.inspection
        rows = checked.rows
    }
}

@MainActor
struct WebRestoreReview {
    let source: WebRestoreSource
    private let existing: [ExchangeRow]
    private let outside: [ExchangeRow]
    private let next: [ExchangeRow]
    private let token: UUID
    private let revision: UUID
    var additions: Int { next.count - existing.count }
    var duplicates: Int { source.rows.count - additions }

    init(source: WebRestoreSource, history: HistoryStore, token: UUID) throws {
        self.source = source
        self.token = token
        revision = history.restoreRevision
        existing = history.restoredWeb
        outside = try history.checkRestore(source.rows, token: token)
        let known = Set(outside.map(\.id))
        // An identical Web trial already visible in Shared History needs no second copy.
        let index = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        let added = try source.rows.filter { row in
            if let old = index[row.id] {
                guard old == row else { throw ManualError.conflict }
                return false
            }
            return !known.contains(row.id)
        }
        next = (existing + added).sorted { $0.id < $1.id }
        _ = try DirectionExchange.encode(next, archive: .restored)
    }

    func confirm(in history: HistoryStore) throws -> WebRestoreRemoval {
        guard additions > 0, history.restoreRevision == revision, history.restoredWeb == existing,
              try history.checkRestore(source.rows, token: token) == outside else { throw ManualError.conflict }
        try history.replaceRestoredWeb(next, replacing: existing, token: token, revision: revision)
        return WebRestoreRemoval(before: next, after: existing, token: token, revision: history.restoreRevision)
    }
}

/// Removal only touches the exact local snapshot. A stale undo never erases a later restore.
@MainActor
struct WebRestoreRemoval {
    private let before: [ExchangeRow]
    private let after: [ExchangeRow]
    private let token: UUID
    private let revision: UUID

    fileprivate init(before: [ExchangeRow], after: [ExchangeRow], token: UUID, revision: UUID) {
        self.before = before
        self.after = after
        self.revision = revision
        self.token = token
    }

    init(row: ExchangeRow, history: HistoryStore) throws {
        guard let token = history.webRestoreToken, history.restoredWeb.contains(row) else { throw ManualError.conflict }
        self.init(before: history.restoredWeb, after: history.restoredWeb.filter { $0 != row },
                  token: token, revision: history.restoreRevision)
    }

    func confirm(in history: HistoryStore) throws {
        try history.replaceRestoredWeb(after, replacing: before, token: token, revision: revision)
    }
}
