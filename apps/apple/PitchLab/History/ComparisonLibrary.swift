import Darwin
import Foundation
import Observation
import PitchLabCore

/// One file per app container. Access is requested per screen. No automatic
/// reads, retention limit eviction, account lookup or legacy History dependency.
@MainActor @Observable
final class ComparisonLibrary {
    typealias Row = ComparisonRecord
    static let device = ComparisonLibrary(folder: {
        #if DEBUG && targetEnvironment(simulator)
        if let raw = ProcessInfo.processInfo.environment["PITCHLAB_TEST_HISTORY"], let id = UUID(uuidString: raw) {
            return URL.temporaryDirectory.appending(path: "Comparison-" + id.uuidString)
        }
        #endif
        return URL.applicationSupportDirectory.appending(path: "PitchLabComparisons")
    }())

    let folder: URL
    private(set) var revision = UUID()
    private var url: URL { folder.appending(path: "attempts-v1.json") }
    init(folder: URL) { self.folder = folder }

    struct Source: Equatable {
        let directory: ino_t
        let volume: dev_t
        let file: ClearFile?
        let bytes: Data?
        let revision: UUID
    }

    struct Snapshot {
        let source: Source
        let rows: [Row]
    }

    enum Change {
        case save(Row), restore([Row]), delete(String), clear, export(Set<String>)
    }

    /// Does not contain executable callbacks. Only the reviewed instance is
    /// consumable once, against its original source and current authorization.
    final class Plan: Identifiable {
        let id = UUID()
        let change: Change
        let source: Source
        let count, duplicates: Int
        fileprivate let bytes: Data
        fileprivate var consumed = false

        fileprivate init(_ change: Change, _ source: Source, _ count: Int, _ duplicates: Int, _ bytes: Data) {
            self.change = change
            self.source = source
            self.count = count
            self.duplicates = duplicates
            self.bytes = bytes
        }
    }

    private func directory() throws -> Int32 {
        try DirectionFileInput.descriptor(for: folder, flags: O_RDONLY | O_DIRECTORY)
    }

    private func prepare() throws {
        let root = folder.deletingLastPathComponent()
        if root.standardizedFileURL.path == URL.applicationSupportDirectory.standardizedFileURL.path {
            _ = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        }
        let fd = try DirectionFileInput.descriptor(for: root, flags: O_RDONLY | O_DIRECTORY)
        defer { close(fd) }
        guard mkdirat(fd, folder.lastPathComponent, 0o700) == 0 || errno == EEXIST else { throw ManualError.invalid }
        let opened = try directory()
        defer { close(opened) }
        var path = folder
        path.removeAllCachedResourceValues()
        if try path.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup != true {
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try path.setResourceValues(values)
        }
    }

    private func source(stage: String? = nil) throws -> Source {
        let fd = try directory()
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw ManualError.invalid }
        var path = folder
        path.removeAllCachedResourceValues()
        guard try path.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else {
            throw ManualError.invalid
        }
        var names = try ClearFile.names(in: folder)
        if let stage {
            guard let index = names.firstIndex(of: stage) else { throw ManualError.conflict }
            names.remove(at: index)
        }
        guard names.isEmpty || names == [url.lastPathComponent] else { throw ManualError.invalid }
        let file = names.isEmpty ? nil : try ClearFile(url, maximum: Row.limit)
        return try Source(directory: info.st_ino, volume: info.st_dev, file: file,
                          bytes: file?.verified(), revision: revision)
    }

    func verify(_ expected: Source) throws {
        guard expected.revision == revision, try source() == expected else { throw ManualError.conflict }
    }

    nonisolated static func decode(_ data: Data) async throws -> [Row] {
        try Task.checkCancellation()
        let rows = try Row.read(data)
        try Task.checkCancellation()
        return rows
    }

    func read() async throws -> Snapshot {
        try Task.checkCancellation()
        try prepare()
        let current = try source()
        let rows: [Row]
        if let data = current.bytes { rows = try await Self.decode(data) }
        else { rows = [] }
        try verify(current)
        return Snapshot(source: current, rows: rows.sorted { $0.id < $1.id })
    }

    func review(_ change: Change, in snapshot: Snapshot) throws -> Plan {
        try verify(snapshot.source)
        var rows = snapshot.rows
        var duplicates = 0
        let count: Int
        switch change {
        case .save, .restore:
            let incoming: [Row]
            if case .save(let record) = change { incoming = [record] }
            else if case .restore(let restored) = change { incoming = restored }
            else { throw ManualError.invalid }
            guard !incoming.isEmpty, incoming.count <= Row.maxRows, Set(incoming.map(\.id)).count == incoming.count
            else { throw ManualError.invalid }
            let existing = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.wire) })
            for row in incoming {
                if let old = existing[row.id] {
                    guard old == row.wire else { throw Row.Failure.conflict }
                    duplicates += 1
                } else { rows.append(row) }
            }
            count = incoming.count - duplicates
        case .delete(let id):
            rows.removeAll { $0.id == id }
            guard rows.count == snapshot.rows.count - 1 else { throw ManualError.conflict }
            count = 1
        case .clear:
            guard !rows.isEmpty else { throw ManualError.invalid }
            count = rows.count
            rows = []
        case .export(let ids):
            rows = rows.filter { ids.contains($0.id) }
            guard !rows.isEmpty, rows.count == ids.count else { throw ManualError.conflict }
            count = rows.count
        }
        let data = try Row.backup(rows.sorted { $0.id < $1.id })
        return Plan(change, snapshot.source, count, duplicates, data)
    }

    /// Serialized, non-suspending publication. Recheck the exact stamp AND
    /// content. A failed verification never triggers a blind compensating write.
    func confirm(_ plan: Plan, validate: () throws -> Void = {}) throws -> Data? {
        guard !plan.consumed, plan.count > 0 else { throw ManualError.conflict }
        plan.consumed = true
        try verify(plan.source)
        if case .export = plan.change { return plan.bytes }

        defer { revision = UUID() }
        func check(_ stage: String?) throws {
            let published = try source(stage: stage)
            guard published.directory == plan.source.directory, published.volume == plan.source.volume,
                  published.bytes == plan.bytes else { throw ManualError.conflict }
        }
        if let file = plan.source.file {
            try file.replaceReviewed(with: plan.bytes) { stage in
                try validate()
                try check(stage)
            }
        } else {
            try insert(plan) {
                try validate()
                try check(nil)
            }
        }
        do { try check(nil) }
        catch { throw ManualError.uncertain }
        return nil
    }

    private func insert(_ plan: Plan, validate: () throws -> Void) throws {
        let dir = try directory()
        defer { close(dir) }
        var statBuffer = stat()
        guard fstat(dir, &statBuffer) == 0, statBuffer.st_ino == plan.source.directory,
              statBuffer.st_dev == plan.source.volume else { throw ManualError.conflict }
        let stageURL = folder.appending(path: ".new-" + UUID().uuidString)
        try plan.bytes.write(to: stageURL, options: [.withoutOverwriting, .completeFileProtection])
        let stage = try ClearFile(stageURL, maximum: Row.limit)
        guard try stage.verified() == plan.bytes else { throw ManualError.uncertain }
        guard renameatx_np(dir, stageURL.lastPathComponent, dir, url.lastPathComponent, UInt32(RENAME_EXCL)) == 0 else {
            try ClearFile.erase([stage], validate: {})
            throw ManualError.conflict
        }
        // After publication a failed read cannot establish what now occupies
        // the path. Never remove an unverified replacement or recommend retry.
        let published: ClearFile
        do {
            published = try ClearFile(url, maximum: Row.limit)
            guard published.stamp.inode == stage.stamp.inode, published.stamp.device == stage.stamp.device,
                  try published.verified() == plan.bytes else { throw ManualError.uncertain }
        } catch { throw ManualError.uncertain }
        do {
            try validate()
            guard try published.verified() == plan.bytes else { throw ManualError.uncertain }
        } catch {
            do {
                guard try published.verified() == plan.bytes else { throw ManualError.uncertain }
                try ClearFile.erase([published], validate: {})
            } catch { throw ManualError.uncertain }
            throw error
        }
    }
}
