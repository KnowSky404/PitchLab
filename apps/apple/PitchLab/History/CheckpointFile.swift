import Darwin
import Foundation

/// One serialized writer per private, backup-excluded directory. The domain
/// supplies its canonical line format and permitted same-ID transitions.
@MainActor
struct CheckpointFile<Row: Identifiable & Equatable> {
    let root: URL
    let directoryName: String
    let capacity: Int
    let line: (Row) -> String
    let parse: (String) throws -> Row
    let canAdvance: (Row, Row) -> Bool

    private var folder: URL { root.appending(path: directoryName) }
    private let name = "progress"
    private let pending = ".pending-v1"
    private var file: URL { folder.appending(path: name) }

    private func encode(_ rows: [Row]) -> Data {
        Data((["1"] + rows.map(line)).joined(separator: "\n").utf8)
    }

    // Backup collision checks must not perform restart cleanup.
    func publishedIDs() throws -> [Row.ID] { try readPublished().map(\.id) }

    func load() throws -> [Row] {
        try discardPending()
        return try readPublished()
    }

    // A process exit before rename can strand one unpublished copy. Never
    // promote it, enumerate arbitrary files, or follow a link to clean it up.
    private func discardPending() throws {
        let dir: Int32
        do { dir = try DirectionFileInput.descriptor(for: folder, flags: O_DIRECTORY | O_RDONLY) }
        catch ManualError.missing { return }
        defer { close(dir) }
        var info = stat()
        guard fstatat(dir, pending, &info, AT_SYMLINK_NOFOLLOW) == 0 else {
            if errno == ENOENT { return }
            throw ManualError.invalid
        }
        guard (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1,
              (0...4096).contains(info.st_size), unlinkat(dir, pending, 0) == 0
        else { throw ManualError.invalid }
    }

    private func readPublished() throws -> [Row] {
        let fd: Int32
        do { fd = try DirectionFileInput.descriptor(for: file, flags: O_RDONLY) }
        catch ManualError.missing { return [] }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, (1...4096).contains(info.st_size) else { throw ManualError.invalid }
        let data = try DirectionFileInput.verifiedBytes(file, cancellable: false)
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        guard lines.count <= capacity + 1, lines.first == "1" else { throw ManualError.invalid }
        let rows = try lines.dropFirst().map(parse)
        guard Set(rows.map(\.id)).count == rows.count, encode(rows) == data else { throw ManualError.invalid }
        return rows
    }

    func replace(_ old: Row?, with next: Row?) throws {
        let original = try load()
        var rows = original
        if let old {
            guard let index = rows.firstIndex(of: old) else { throw ManualError.conflict }
            if let next {
                guard next.id == old.id, canAdvance(old, next) else { throw ManualError.conflict }
                rows[index] = next
            } else {
                rows.remove(at: index)
            }
        } else {
            guard let next, rows.count < capacity, !rows.contains(where: { $0.id == next.id })
            else { throw ManualError.conflict }
            rows.insert(next, at: 0)
        }
        guard rows != original else { return }
        if let next, try parse(line(next)) != next { throw ManualError.invalid }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let parent = try DirectionFileInput.descriptor(for: root, flags: O_DIRECTORY | O_RDONLY)
        defer { close(parent) }
        guard mkdirat(parent, directoryName, 0o700) == 0 || errno == EEXIST else { throw ManualError.invalid }
        let dir = try DirectionFileInput.descriptor(for: folder, flags: O_DIRECTORY | O_RDONLY)
        defer { close(dir) }
        var directory = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let stage = folder.appending(path: pending)
        let data = encode(rows)
        guard data.count <= 4096 else { throw ManualError.invalid }
        try data.write(to: stage, options: [.withoutOverwriting, .completeFileProtection])
        defer { unlinkat(dir, pending, 0) }
        guard try DirectionFileInput.verifiedBytes(stage, cancellable: false) == data,
              try readPublished() == original, renameat(dir, pending, dir, name) == 0 else { throw ManualError.conflict }
        guard try readPublished() == rows else { throw ManualError.uncertain }
    }
}
