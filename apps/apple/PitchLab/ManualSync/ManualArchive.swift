import Foundation

/// One protected snapshot for imported summaries. No changes to the layout of
/// original device files or the CloudKit queue. A failed replacement is all-or-none.
struct ManualArchive {
    let root: URL
    private var folder: URL { root.appending(path: "manual") }
    private var file: URL { folder.appending(path: ManualBackup.filename) }

    func load() throws -> [HistoryEntry] {
        do {
            return try ManualBackup.decode(Data(contentsOf: file))
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    private var exchangeFile: URL { folder.appending(path: DirectionExchange.filename) }

    func loadExchange() throws -> [ExchangeRow] {
        do {
            return try DirectionExchange.decode(DirectionFileInput.verifiedBytes(exchangeFile))
        } catch ManualError.missing {
            return []
        }
    }

    func replaceExchange(_ rows: [ExchangeRow]) throws {
        try write(DirectionExchange.encode(rows), to: exchangeFile)
    }

    func replace(_ entries: [HistoryEntry]) throws {
        try write(ManualBackup.encode(entries), to: file)
    }

    private func write(_ data: Data, to destination: URL) throws {
        var path = folder
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try path.setResourceValues(values)
        try data.write(to: destination, options: [.atomic, .completeFileProtection])
    }

    /// Reject collisions even when an account is signed out. Never open account
    /// files or include their contents in the preview or provider payload.
    func rejectAccountIDs(in rows: [HistoryEntry]) throws {
        try rejectAccountKeys(rows.map { $0.id.uuidString })
    }

    func rejectAccountKeys(_ keys: [String]) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: root.path) else { return }
        let names = Set(keys.map { $0 + ".json" })
        for directory in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let name = directory.lastPathComponent
            if name.hasPrefix("pending-") || name.hasPrefix("cache-") {
                let accountFiles = try manager.contentsOfDirectory(atPath: directory.path)
                if !names.isDisjoint(with: accountFiles) { throw ManualError.conflict }
            }
        }
    }
}
