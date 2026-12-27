import Darwin
import Foundation

/// Import the reviewed rows, never a second read of a user-controlled path.
@MainActor
struct DirectionImportReview {
    private let local: [ExchangeRow]
    private let incoming: [ExchangeRow]
    let additions: Int
    var duplicates: Int { incoming.count - additions }
    var webCount: Int { incoming.count(where: \.isWeb) }
    var appleCount: Int { incoming.count - webCount }

    init(rows: [ExchangeRow], history: HistoryStore) throws {
        guard !rows.isEmpty else { throw ManualError.invalid }
        local = try history.transferRows(.exchange)
        try history.validateTransfer(rows)
        additions = try DirectionExchange.merge(local, rows).count - local.count
        incoming = rows
    }

    func confirm(history: HistoryStore) throws {
        try history.importExchange(incoming, expected: local, fromFile: true)
    }
}

extension ManualArchive {
    /// File import only. Original device history and both provider paths remain untouched.
    /// The app owns this directory and serializes all archive updates on MainActor.
    @MainActor
    func commitFileImport(
        _ next: [ExchangeRow], replacing expected: [ExchangeRow],
        archive: DirectionExchange.Archive = .exchange, afterPublication: () throws -> Void
    ) throws {
        try publishFile(try DirectionExchange.encode(next, archive: archive), name: archive.filename,
                        empty: expected.isEmpty, matches: { try DirectionExchange.decode($0, archive: archive) == expected },
                        afterPublication: afterPublication)
    }

    @MainActor
    func commitSessions(
        _ next: [WebSession], replacing expected: [WebSession], afterPublication: () throws -> Void
    ) throws {
        try publishFile(try WebSessionFile.encode(next), name: WebSessionFile.name, empty: expected.isEmpty,
                        matches: { try WebSessionFile.decode($0) == expected }, afterPublication: afterPublication)
    }

    @MainActor
    func commitPortable(_ library: FilesLibrary, replacing prior: FilesLibrary,
                        afterPublication: () throws -> Void) throws {
        try publishFile(try library.bytes(), name: FilesLibrary.filename, empty: prior.rows.isEmpty,
                        matches: { try FilesLibrary.decode($0) == prior }, afterPublication: afterPublication)
    }

    @MainActor func createVocalLibrary(_ bytes: Data, verify: () throws -> Void) throws {
        try publishFile(bytes, name: VocalArchive.filename, empty: true, matches: { _ in false },
                        afterPublication: verify)
    }

    @MainActor private func publishFile(
        _ newBytes: Data, name: String, empty: Bool,
        matches: (Data) throws -> Bool, afterPublication: () throws -> Void
    ) throws {
        var folder = root.appending(path: "manual")
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        let rootFD = try DirectionFileInput.descriptor(for: root, flags: O_DIRECTORY | O_RDONLY)
        defer { close(rootFD) }
        guard mkdirat(rootFD, "manual", 0o700) == 0 || errno == EEXIST else { throw ManualError.invalid }
        let dir = openat(rootFD, "manual", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { throw ManualError.invalid }
        defer { close(dir) }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)

        let path = folder.appending(path: name)
        var prior = stat()
        let present = fstatat(dir, name, &prior, AT_SYMLINK_NOFOLLOW) == 0
        let preimage: Data?
        if present {
            let original = try DirectionFileInput.verifiedBytes(path)
            preimage = original
            guard try matches(original) else { throw ManualError.conflict }
        } else {
            guard errno == ENOENT, empty else { throw ManualError.conflict }
            preimage = nil
        }

        let stagingName = ".direction-" + UUID().uuidString
        let stage = folder.appending(path: stagingName)
        try newBytes.write(to: stage, options: [.withoutOverwriting, .completeFileProtection])
        var removeStage = true
        defer { if removeStage { unlinkat(dir, stagingName, 0) } }
        guard try DirectionFileInput.verifiedBytes(stage) == newBytes else { throw ManualError.invalid }
        try Task.checkCancellation()
        let flags = UInt32(present ? RENAME_SWAP : RENAME_EXCL)
        guard renameatx_np(dir, stagingName, dir, name, flags) == 0 else { throw ManualError.conflict }
        // After a swap, never unlink the preimage until we know which bytes are active.
        removeStage = false
        guard !present || (try? DirectionFileInput.verifiedBytes(stage, cancellable: false)) == preimage else {
            throw ManualError.uncertain
        }
        do {
            try afterPublication()
            guard try DirectionFileInput.verifiedBytes(path, cancellable: false) == newBytes else { throw ManualError.invalid }
            removeStage = present
        } catch {
            // Never replace a file that changed independently, or discard the recovery copy.
            guard (try? DirectionFileInput.verifiedBytes(path, cancellable: false)) == newBytes else { throw ManualError.uncertain }
            if let preimage {
                guard (try? DirectionFileInput.verifiedBytes(stage, cancellable: false)) == preimage,
                      renameatx_np(dir, stagingName, dir, name, UInt32(RENAME_SWAP)) == 0,
                      (try? DirectionFileInput.verifiedBytes(path, cancellable: false)) == preimage else { throw ManualError.uncertain }
            } else {
                guard renameatx_np(dir, name, dir, stagingName, UInt32(RENAME_EXCL)) == 0,
                      fstatat(dir, name, &prior, AT_SYMLINK_NOFOLLOW) < 0, errno == ENOENT
                else { throw ManualError.uncertain }
            }
            guard (try? DirectionFileInput.verifiedBytes(stage, cancellable: false)) == newBytes else { throw ManualError.uncertain }
            removeStage = true
            throw error
        }
    }
}

extension ManualArchive {
    /// Only the existing Apple summary archive is replaced. Compare the exact
    /// preimage, including absence versus a valid empty file.
    @MainActor
    func commitAppleBackup(
        _ rows: [HistoryEntry], replacing original: Data?, afterPublication: () throws -> Void
    ) throws {
        try publishFile(try ManualBackup.encode(rows), name: ManualBackup.filename,
                        empty: original == nil, matches: { $0 == original },
                        afterPublication: afterPublication)
    }

    func applePreimage() throws -> Data? {
        do {
            return try DirectionFileInput.verifiedBytes(root.appending(path: "manual").appending(path: ManualBackup.filename))
        } catch ManualError.missing { return nil }
    }
}

extension HistoryFolder {
    /// Check the UUID and complete input before including a device score.
    /// Reuse the strict v1 decoder to reject extra fields and duplicate keys.
    func backupScores() throws -> [HistoryEntry] {
        let handle: Int32
        do { handle = try DirectionFileInput.descriptor(for: url, flags: O_DIRECTORY | O_RDONLY) }
        catch ManualError.missing { return [] }
        defer { close(handle) }
        let files = try FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ).filter { $0.pathExtension == "json" }
        guard files.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
        return try files.map { path in
            let bytes = try DirectionFileInput.verifiedBytes(path)
            guard bytes.count <= 1024 else { throw ManualError.invalid }
            let row = try ManualBackup.decodeScore(bytes)
            guard path.lastPathComponent == file(row.id).lastPathComponent else { throw ManualError.invalid }
            return row
        }
    }
}
