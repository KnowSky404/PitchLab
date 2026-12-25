import Foundation

extension ExchangeRow {
    func appleEntry() throws -> HistoryEntry {
        guard !isWeb else { throw ManualError.invalid }
        return try JSONDecoder().decode(HistoryEntry.self, from: Data(source.utf8))
    }
}

/// A preview freezes the destination, action and input snapshots. It is owned
/// by the visible settings page only. No mutation is performed during preview.
struct ManualTransfer {
    enum Action { case upload, download }

    private let provider: ManualProvider
    private let snapshot: ManualSnapshot
    private let local: [ExchangeRow]
    private let remote: [ExchangeRow]
    private let upload: Data?
    let action: Action
    let additions: Int

    var destination: String { provider.destination }
    var creating: Bool { snapshot.data == nil }
    var localCount: Int { local.count }
    var remoteCount: Int { remote.count }
    var shared: Bool { provider.scope == .exchange }
    var trialCount: Int { (action == .upload ? local : remote).filter(\.isWeb).count }
    var summaryCount: Int { (action == .upload ? localCount : remoteCount) - trialCount }

    @MainActor
    static func preview(_ action: Action, provider: ManualProvider, history: HistoryStore) async throws -> Self {
        let local = try history.transferRows(provider.scope)
        let snapshot = try await provider.read()
        try Task.checkCancellation()
        guard try history.transferRows(provider.scope) == local else { throw ManualError.conflict }
        if action == .download && snapshot.data == nil { throw ManualError.missing }
        let remote = try snapshot.data.map(provider.scope.decode) ?? []
        try history.validateTransfer(remote, incoming: action == .download)
        let merged: [ExchangeRow]
        switch provider.scope {
        case .exchange:
            merged = try DirectionExchange.merge(local, remote)
        case .apple:
            // Apple v1 retains its original byte limit without the exchange wrapper.
            let union = try ManualBackup.merge(local.map { try $0.appleEntry() }, remote.map { try $0.appleEntry() })
            merged = try union.map(ExchangeRow.init(apple:))
        }
        let count = merged.count - (action == .upload ? remote.count : local.count)
        let upload = action == .upload ? try provider.scope.encode(merged) : nil
        return ManualTransfer(provider: provider, snapshot: snapshot, local: local, remote: remote,
                              upload: upload, action: action, additions: count)
    }

    @MainActor
    func confirm(history: HistoryStore) async throws {
        try Task.checkCancellation()
        guard try history.transferRows(provider.scope) == local else { throw ManualError.conflict }
        try history.validateTransfer(remote, incoming: action == .download)
        guard additions > 0 else { return }
        if let upload {
            // The provider checks the original version and verifies the write.
            try await provider.write(upload, replacing: snapshot)
        } else {
            let fresh = try await provider.read()
            try Task.checkCancellation()
            guard fresh.data == snapshot.data, fresh.etag == snapshot.etag else { throw ManualError.conflict }
            switch provider.scope {
            case .apple:
                try history.importManual(remote.map { try $0.appleEntry() }, expected: local.map { try $0.appleEntry() })
            case .exchange:
                try history.importExchange(remote, expected: local)
            }
        }
    }
}
