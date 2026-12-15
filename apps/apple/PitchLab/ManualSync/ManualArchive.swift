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

    func replace(_ entries: [HistoryEntry]) throws {
        let data = try ManualBackup.encode(entries)
        var path = folder
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try path.setResourceValues(values)
        try data.write(to: file, options: [.atomic, .completeFileProtection])
    }

    /// Reject collisions even when an account is signed out. Never open account
    /// files or include their contents in the preview or provider payload.
    func rejectAccountIDs(in rows: [HistoryEntry]) throws {
        let manager = FileManager.default
        guard manager.fileExists(atPath: root.path) else { return }
        let names = Set(rows.map { $0.id.uuidString + ".json" })
        for directory in try manager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) {
            let name = directory.lastPathComponent
            if name.hasPrefix("pending-") || name.hasPrefix("cache-") {
                let accountFiles = try manager.contentsOfDirectory(atPath: directory.path)
                if !names.isDisjoint(with: accountFiles) { throw ManualError.conflict }
            }
        }
    }
}
