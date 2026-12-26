import Darwin
import Foundation
import PitchLabCore

/// Minimal checkpoint. The schema cannot hold answers, pitches, accuracy or response times.
struct DirectionAttempt: Equatable, Identifiable {
    enum Status: String { case incomplete, abandoned, invalid }

    let id: UUID
    let started: Int64
    let elapsed: Int64
    let mode: DirectionMode
    let level: Int
    let status: Status
    let answered: Int
    let valid: Int
    let invalid: Int

    var omissions: Int { mode.trialCount - answered }

    init?(_ round: DirectionRound, id: UUID, started: Int64, elapsed: Int64, for mode: DirectionMode = .practice) {
        guard round.mode == mode, round.attempted > 0 else { return nil }
        switch round.status {
        case .completed: return nil
        case .incomplete: status = .incomplete
        case .invalid: status = .invalid
        case .abandoned: status = .abandoned
        }
        self.id = id
        self.started = started
        self.elapsed = elapsed
        self.mode = mode
        level = round.level
        answered = round.answered
        valid = round.validPairs
        invalid = round.invalidPairs
    }

    var line: String {
        "\(id.uuidString):\(started):\(mode.rawValue):\(level):\(status.rawValue):\(answered):\(valid):\(invalid):\(elapsed)"
    }

    init(line: String, for expected: DirectionMode) throws {
        let fields = line.components(separatedBy: ":")
        guard fields.count == 9, let id = UUID(uuidString: fields[0]),
              let started = Int64(fields[1]), (0...253402300799).contains(started),
              let mode = DirectionMode(rawValue: fields[2]), mode == expected,
              let elapsed = Int64(fields[8]), (0...253402300799).contains(elapsed),
              let level = Int(fields[3]), DirectionRound.levels.contains(level),
              let status = Status(rawValue: fields[4]),
              let answered = Int(fields[5]), (0..<mode.trialCount).contains(answered),
              let valid = Int(fields[6]), (answered...answered + 1).contains(valid),
              let invalid = Int(fields[7]), (0...1).contains(invalid),
              (1...answered + 1).contains(valid + invalid),
              status == .incomplete || valid == answered,
              status != .invalid || invalid == 1 else { throw ManualError.invalid }
        self.id = id
        self.started = started
        self.elapsed = elapsed
        self.mode = mode
        self.level = level
        self.status = status
        self.answered = answered
        self.valid = valid
        self.invalid = invalid
    }
}

/// One main-actor writer in the private sandbox. Compare the last checkpoint
/// before every update so a deleted or replaced row cannot be recreated.
@MainActor
struct DirectionAttempts {
    let root: URL
    static let capacity = 32
    let mode: DirectionMode

    init(root: URL, mode: DirectionMode = .practice) {
        self.root = root
        self.mode = mode
    }

    // Keep the v1 practice directory byte-compatible. A different mode
    // cannot consume its capacity, block recovery or be accepted on read.
    private var directoryName: String { mode == .practice ? "direction-attempts" : "direction-assessments" }
    private var folder: URL { root.appending(path: directoryName) }
    private let name = "progress"
    private let pending = ".pending-v1"
    private var file: URL { folder.appending(path: name) }

    private func encode(_ rows: [DirectionAttempt]) -> Data {
        Data((["1"] + rows.map(\.line)).joined(separator: "\n").utf8)
    }

    func load() throws -> [DirectionAttempt] {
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

    private func readPublished() throws -> [DirectionAttempt] {
        let fd: Int32
        do { fd = try DirectionFileInput.descriptor(for: file, flags: O_RDONLY) }
        catch ManualError.missing { return [] }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1, (1...4096).contains(info.st_size) else { throw ManualError.invalid }
        let data = try DirectionFileInput.verifiedBytes(file, cancellable: false)
        let lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\n")
        guard lines.count <= Self.capacity + 1, lines.first == "1" else { throw ManualError.invalid }
        let rows = try lines.dropFirst().map { try DirectionAttempt(line: $0, for: mode) }
        guard Set(rows.map(\.id)).count == rows.count, encode(rows) == data else { throw ManualError.invalid }
        return rows
    }

    func replace(_ old: DirectionAttempt?, with next: DirectionAttempt?) throws {
        let original = try load()
        var rows = original
        if let old {
            guard let index = rows.firstIndex(of: old) else { throw ManualError.conflict }
            if let next {
                guard old.status == .incomplete, next.id == old.id, next.started == old.started,
                      next.mode == old.mode, next.level == old.level,
                      next.elapsed >= old.elapsed, next.answered >= old.answered else { throw ManualError.conflict }
                rows[index] = next
            } else {
                rows.remove(at: index)
            }
        } else {
            guard let next, rows.count < Self.capacity, !rows.contains(where: { $0.id == next.id })
            else { throw ManualError.conflict }
            rows.insert(next, at: 0)
        }
        guard rows != original else { return }
        if let next { _ = try DirectionAttempt(line: next.line, for: mode) }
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
        try data.write(to: stage, options: [.withoutOverwriting, .completeFileProtection])
        defer { unlinkat(dir, pending, 0) }
        guard try DirectionFileInput.verifiedBytes(stage, cancellable: false) == data,
              try readPublished() == original, renameat(dir, pending, dir, name) == 0 else { throw ManualError.conflict }
        guard try readPublished() == rows else { throw ManualError.uncertain }
    }
}

struct AttemptList: Equatable {
    var rows: [DirectionAttempt] = []
    var conflicts: Set<UUID> = []
}

/// The first play must be explicitly authorized. On a transient update
/// failure retain the last verified value for a later exact-match cleanup.
/// Never turn a failed update into a new insertion.
@MainActor
struct AttemptWriter {
    private(set) var checkpoint: DirectionAttempt?

    mutating func update(
        _ next: DirectionAttempt?, begin: Bool = false, in log: DirectionAttempts
    ) throws {
        guard begin ? checkpoint == nil && next != nil : checkpoint != nil else { return }
        defer {
            if next?.status != .incomplete { checkpoint = nil }
        }
        try log.replace(checkpoint, with: next)
        checkpoint = next
    }
}
