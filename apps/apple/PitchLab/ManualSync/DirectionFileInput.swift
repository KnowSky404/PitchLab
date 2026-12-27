import Darwin
import Foundation

/// A Files selection is consumed once, as bytes. The preview retains no URL,
/// bookmark or open access to the selected document.
enum DirectionFileInput {
    static func load(_ selected: URL) async throws -> [ExchangeRow] {
        let data = try await selectedBytes(selected)
        return try DirectionExchange.decode(data)
    }

    static func selectedBytes(_ selected: URL, maximum: Int = DirectionExchange.limit) async throws -> Data {
        try Task.checkCancellation()
        let scoped = selected.startAccessingSecurityScopedResource()
        defer { if scoped { selected.stopAccessingSecurityScopedResource() } }
        // A sandboxed local URL may not require a security scope. The open
        // operation still has to succeed and satisfy the same checks.
        let before = try identity(selected, maximum: maximum)
        var error: NSError?
        var result: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: selected, options: .withoutChanges, error: &error) { url in
            result = Result { try read(url, expected: before, cancellable: true) }
        }
        try Task.checkCancellation()
        guard error == nil, let result else { throw ManualError.invalid }
        let data = try result.get()
        guard try identity(selected, maximum: maximum) == before else { throw ManualError.conflict }
        return data
    }

    struct Identity: Equatable {
        let device: dev_t
        let inode: ino_t
        let size: Int
        let modified: (Int, Int)
        let changed: (Int, Int)

        init(_ descriptor: Int32, maximum: Int = DirectionExchange.limit) throws {
            var info = stat()
            guard fstat(descriptor, &info) == 0,
                  (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1,
                  info.st_size > 0 else { throw ManualError.invalid }
            guard info.st_size <= maximum else { throw ManualError.tooLarge }
            device = info.st_dev
            inode = info.st_ino
            size = Int(info.st_size)
            modified = (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec)
            changed = (info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec)
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.device == rhs.device && lhs.inode == rhs.inode && lhs.size == rhs.size &&
                lhs.modified == rhs.modified && lhs.changed == rhs.changed
        }
    }

    static func descriptor(for url: URL, flags: Int32) throws -> Int32 {
        guard url.isFileURL, (url.host ?? "").isEmpty,
              url.query == nil, url.fragment == nil else { throw ManualError.invalid }
        let path = url.path(percentEncoded: false)
        guard path.hasPrefix("/"), !path.utf8.contains(0),
              !path.split(separator: "/").contains("..") else { throw ManualError.invalid }
        // Normalize only the Darwin system aliases. Never follow arbitrary
        // links, including linked parents and dangling provider paths.
        let absolute = path.hasPrefix("/var/") || path.hasPrefix("/tmp/") ? "/private" + path : path
        let fd = open(absolute, flags | O_NOFOLLOW_ANY | O_CLOEXEC | O_NONBLOCK)
        if fd < 0, errno == ENOENT { throw ManualError.missing }
        guard fd >= 0 else { throw ManualError.invalid }
        return fd
    }

    static func verifiedBytes(_ url: URL, cancellable: Bool = true, maximum: Int = DirectionExchange.limit) throws -> Data {
        let before = try identity(url, maximum: maximum)
        do {
            let data = try read(url, expected: before, cancellable: cancellable)
            guard try identity(url, maximum: maximum) == before else { throw ManualError.conflict }
            return data
        } catch ManualError.missing {
            throw ManualError.conflict
        }
    }

    static func identity(_ url: URL, maximum: Int = DirectionExchange.limit) throws -> Identity {
        let fd = try descriptor(for: url, flags: O_EVTONLY)
        defer { close(fd) }
        return try Identity(fd, maximum: maximum)
    }

    private static func read(_ url: URL, expected: Identity, cancellable: Bool) throws -> Data {
        let fd = try descriptor(for: url, flags: O_RDONLY)
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        guard try Identity(fd, maximum: expected.size) == expected else { throw ManualError.conflict }
        var data = Data()
        while let part = try handle.read(upToCount: min(65_536, expected.size + 1 - data.count)), !part.isEmpty {
            if cancellable { try Task.checkCancellation() }
            data.append(part)
            guard data.count <= expected.size else { throw ManualError.conflict }
        }
        guard data.count == expected.size, try Identity(fd, maximum: expected.size) == expected else { throw ManualError.conflict }
        return data
    }
}
