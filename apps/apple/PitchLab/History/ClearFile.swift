import Darwin
import Foundation

/// A review holds only file identities. Bytes used for compensation live only
/// inside the synchronous, single-writer confirmation on the main actor.
struct ClearFile: Equatable {
    let url: URL
    let stamp: DirectionFileInput.Identity
    private let volume: dev_t
    private let folder: ino_t

    init(_ url: URL, maximum: Int) throws {
        self.url = url
        let dir = try DirectionFileInput.descriptor(for: url.deletingLastPathComponent(), flags: O_RDONLY | O_DIRECTORY)
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0 else { throw ManualError.invalid }
        volume = info.st_dev
        folder = info.st_ino
        stamp = try DirectionFileInput.identity(url, maximum: maximum)
        guard matches(dir) else { throw ManualError.conflict }
    }

    func verified() throws -> Data {
        let bytes = try DirectionFileInput.verifiedBytes(url, cancellable: false, maximum: stamp.size)
        guard try DirectionFileInput.identity(url, maximum: stamp.size) == stamp else { throw ManualError.conflict }
        return bytes
    }

    static func names(in directory: URL) throws -> [String] {
        let fd: Int32
        do { fd = try DirectionFileInput.descriptor(for: directory, flags: O_RDONLY | O_DIRECTORY) }
        catch ManualError.missing { return [] }
        defer { close(fd) }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    private var parent: URL { url.deletingLastPathComponent() }
    private var name: String { url.lastPathComponent }

    private func directory() throws -> Int32 {
        let fd = try DirectionFileInput.descriptor(for: parent, flags: O_RDONLY | O_DIRECTORY)
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_dev == volume, info.st_ino == folder else {
            close(fd)
            throw ManualError.conflict
        }
        return fd
    }

    private func matches(_ dir: Int32) -> Bool {
        let fd = openat(dir, name, O_EVTONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        return (try? DirectionFileInput.Identity(fd, maximum: stamp.size)) == stamp
    }

    private func remove() throws {
        let dir = try directory()
        defer { close(dir) }
        guard matches(dir), unlinkat(dir, name, 0) == 0 else { throw ManualError.conflict }
    }

    private func absent() -> Bool {
        guard let dir = try? directory() else { return false }
        defer { close(dir) }
        var info = stat()
        return fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) < 0 && errno == ENOENT
    }

    /// Sidecars first, scores second. Restore scores before their sidecars.
    /// No journal or promise of crash atomicity across device files.
    @MainActor static func erase(_ files: [Self], validate: () throws -> Void) throws {
        let originals = try files.map { try $0.verified() }
        var removed = 0
        do {
            for file in files {
                try file.remove()
                removed += 1
                try validate()
            }
            guard files.allSatisfy({ $0.absent() }) else { throw ManualError.conflict }
        } catch {
            var uncertain = false
            for index in (0..<removed).reversed() {
                let file = files[index]
                do {
                    guard file.absent() else { throw ManualError.conflict }
                    try originals[index].write(to: file.url, options: [.withoutOverwriting, .completeFileProtection])
                    guard try DirectionFileInput.verifiedBytes(file.url, cancellable: false) == originals[index]
                    else { throw ManualError.conflict }
                } catch { uncertain = true }
            }
            if uncertain { throw ManualError.uncertain }
            throw error
        }
    }

    /// A library or vocal category lives in one file. Swap only that file,
    /// verify both sides and remove the displaced copy before reporting success.
    @MainActor func replace(with data: Data, validate: () throws -> Void) throws {
        try replaceReviewed(with: data) { _ in try validate() }
    }

    /// Allow a closed directory to check its exact layout before committing.
    @MainActor func replaceReviewed(with data: Data, validateStage: (String) throws -> Void) throws {
        let original = try verified()
        let dir = try directory()
        defer { close(dir) }
        let stage = parent.appending(path: ".clear-" + UUID().uuidString)
        let staged: Self
        do {
            try data.write(to: stage, options: [.withoutOverwriting, .completeFileProtection])
            staged = try Self(stage, maximum: data.count)
        } catch {
            var info = stat()
            guard fstatat(dir, stage.lastPathComponent, &info, AT_SYMLINK_NOFOLLOW) < 0,
                  errno == ENOENT else { throw ManualError.uncertain }
            throw error
        }
        func swap() throws {
            guard renameatx_np(dir, name, dir, stage.lastPathComponent, UInt32(RENAME_SWAP)) == 0
            else { throw ManualError.conflict }
        }
        do {
            guard try staged.verified() == data, staged.matches(dir), matches(dir) else { throw ManualError.conflict }
            try swap()
        } catch {
            guard (try? staged.remove()) != nil else { throw ManualError.uncertain }
            throw error
        }

        func checked(_ path: URL, _ before: Self, _ bytes: Data) throws -> Self {
            let file = try Self(path, maximum: bytes.count)
            guard file.stamp.inode == before.stamp.inode, file.stamp.device == before.stamp.device,
                  try file.verified() == bytes, file.matches(dir) else { throw ManualError.uncertain }
            return file
        }
        do {
            try validateStage(stage.lastPathComponent)
            _ = try checked(url, staged, data)
            try checked(stage, self, original).remove()
        } catch {
            do {
                _ = try checked(url, staged, data)
                _ = try checked(stage, self, original)
                try swap()
                _ = try checked(url, self, original)
                try checked(stage, staged, data).remove()
            } catch { throw ManualError.uncertain }
            throw error
        }
    }
}
