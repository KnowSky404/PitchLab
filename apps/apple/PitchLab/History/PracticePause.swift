import Darwin
import Foundation
import PitchLabCore

/// An explicit, single-use practice bookmark. Never a partial HistoryEntry.
struct PracticePause: Equatable {
    let id: UUID
    let level: Int
    let answered: Int

    init?(round: DirectionRound, previous: Int, id: UUID) {
        guard round.mode == .practice, round.phase == .answered,
              (0..<round.trialCount).contains(previous),
              round.answered > 0, previous + round.answered < round.trialCount else { return nil }
        self.id = id
        level = round.level
        answered = previous + round.answered
    }

    var bytes: Data { Data("1:\(id.uuidString):\(level):\(answered)".utf8) }

    init?(bytes: Data) {
        let parts = String(decoding: bytes, as: UTF8.self).components(separatedBy: ":")
        guard parts.count == 4, parts[0] == "1", let id = UUID(uuidString: parts[1]),
              let level = Int(parts[2]), DirectionRound.levels.contains(level),
              let answered = Int(parts[3]), (1..<DirectionMode.practice.trialCount).contains(answered)
        else { return nil }
        self.id = id
        self.level = level
        self.answered = answered
        guard self.bytes == bytes else { return nil }
    }
}

/// Serialized by the app's main actor in its private sandbox. The file is independent
/// of scored history, account archives and manual transfer eligibility.
@MainActor
struct PracticePauseFile {
    let root: URL
    private var folder: URL { root.appending(path: "practice-pause") }
    private let name = "bookmark"
    private var path: URL { folder.appending(path: name) }

    func load() throws -> PracticePause? {
        do {
            let descriptor = try DirectionFileInput.descriptor(for: path, flags: O_RDONLY)
            defer { close(descriptor) }
            var info = stat()
            guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
                  info.st_nlink == 1, (1...64).contains(info.st_size),
                  let pause = PracticePause(bytes: try DirectionFileInput.verifiedBytes(path))
            else { throw ManualError.invalid }
            return pause
        } catch ManualError.missing { return nil }
    }

    func save(_ pause: PracticePause, afterPublication: () throws -> Void = {}) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let parent = try DirectionFileInput.descriptor(for: root, flags: O_DIRECTORY | O_RDONLY)
        defer { close(parent) }
        guard mkdirat(parent, "practice-pause", 0o700) == 0 || errno == EEXIST else { throw ManualError.invalid }
        let dir = try DirectionFileInput.descriptor(for: folder, flags: O_DIRECTORY | O_RDONLY)
        defer { close(dir) }
        var directory = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        guard try load() == nil else { throw ManualError.conflict }
        let temp = UUID().uuidString
        let stage = folder.appending(path: temp)
        try pause.bytes.write(to: stage, options: [.withoutOverwriting, .completeFileProtection])
        defer { unlinkat(dir, temp, 0) }
        guard try DirectionFileInput.verifiedBytes(stage) == pause.bytes,
              renameatx_np(dir, temp, dir, name, UInt32(RENAME_EXCL)) == 0 else { throw ManualError.conflict }
        // Once published, retire the live round before a fallible readback. It must
        // never become both a completed score and a recoverable bookmark.
        do {
            try afterPublication()
            guard try load() == pause else { throw ManualError.uncertain }
        } catch { throw ManualError.uncertain }
    }

    func consume(_ pause: PracticePause) throws {
        let dir = try DirectionFileInput.descriptor(for: folder, flags: O_DIRECTORY | O_RDONLY)
        defer { close(dir) }
        guard try load() == pause else { throw ManualError.conflict }
        guard unlinkat(dir, name, 0) == 0, try load() == nil else { throw ManualError.uncertain }
    }
}
