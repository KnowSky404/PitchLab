import Foundation

/// A preview freezes the destination, action and input snapshots. It is owned
/// by the visible settings page only. No mutation is performed during preview.
struct ManualTransfer {
    enum Action { case upload, download }

    private let provider: ManualProvider
    private let snapshot: ManualSnapshot
    private let local: [HistoryEntry]
    private let remote: [HistoryEntry]
    private let upload: Data?
    let action: Action
    let additions: Int

    var destination: String { provider.destination }
    var creating: Bool { snapshot.data == nil }
    var localCount: Int { local.count }
    var remoteCount: Int { remote.count }

    @MainActor
    static func preview(_ action: Action, provider: ManualProvider, history: HistoryStore) async throws -> Self {
        let local = try history.manualRows()
        let snapshot = try await provider.read()
        try Task.checkCancellation()
        guard try history.manualRows() == local else { throw ManualError.conflict }
        if action == .download && snapshot.data == nil { throw ManualError.missing }
        let remote = try snapshot.data.map(ManualBackup.decode) ?? []
        try history.validateManualIncoming(remote)
        let merged = try ManualBackup.merge(local, remote)
        let count = merged.count - (action == .upload ? remote.count : local.count)
        let upload = action == .upload ? try ManualBackup.encode(merged) : nil
        return ManualTransfer(provider: provider, snapshot: snapshot, local: local, remote: remote,
                              upload: upload, action: action, additions: count)
    }

    @MainActor
    func confirm(history: HistoryStore) async throws {
        try Task.checkCancellation()
        guard try history.manualRows() == local else { throw ManualError.conflict }
        try history.validateManualIncoming(remote)
        guard additions > 0 else { return }
        if let upload {
            // The provider checks the original version and verifies the write.
            try await provider.write(upload, replacing: snapshot)
        } else {
            let fresh = try await provider.read()
            try Task.checkCancellation()
            guard fresh.data == snapshot.data, fresh.etag == snapshot.etag else { throw ManualError.conflict }
            try history.importManual(remote, expected: local)
        }
    }
}
