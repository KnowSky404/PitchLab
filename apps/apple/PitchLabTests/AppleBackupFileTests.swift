import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct AppleBackupFileTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var archive: ManualArchive { ManualArchive(root: root) }
    private var device: HistoryFolder { HistoryFolder(url: root.appending(path: "device")) }
    private var file: URL { root.appending(path: "manual").appending(path: ManualBackup.filename) }
    private var vocals: VocalHistory { VocalHistory(folder: root.appending(path: "voice")) }
    private func cleanup() { try? FileManager.default.removeItem(at: root) }
    private func score(_ id: UUID = UUID(), correct: Int = 7, mode: DirectionMode = .practice) throws -> HistoryEntry {
        try #require(HistoryEntry(id: id, completedAt: Date(timeIntervalSince1970: 1_800_000_000.123),
                                  mode: mode, level: 1200, correct: correct))
    }

    @Test func filesRoundTripPreservesIDsAndExistingSources() async throws {
        defer { cleanup() }
        let one = try score(), two = try score(mode: .assessment), three = try score()
        try device.save(one)
        try archive.replace([two])
        let shared = try ExchangeRow(apple: score())
        try archive.replaceExchange([shared])
        try HistoryFolder(url: root.appending(path: "cache-fixture")).save(score())
        let store = HistoryStore(root: root)
        let plan = try store.reviewAppleFile(vocals: vocals)
        let payload = try store.confirmAppleFile(plan, vocals: vocals)
        let copy = try #require(payload)
        let original = try ManualBackup.encode([one, two])
        #expect(copy == original)
        let input = root.appending(path: "copy.json")
        try ManualBackup.encode([two, three]).write(to: input)
        let data = try await DirectionFileInput.selectedBytes(input)
        let review = try store.reviewAppleFile(data, vocals: vocals)
        #expect(review.restoring && review.additions == 1 && review.duplicates == 1)
        #expect(try archive.load() == [two])
        try FileManager.default.removeItem(at: input)
        #expect(try store.confirmAppleFile(review, vocals: vocals) == nil)
        let fresh = HistoryStore(root: root)
        #expect(Set(fresh.entries.map(\.id)) == [one.id, two.id, three.id])
        #expect(fresh.sharedHistory == [shared] && fresh.devicePracticeTrials(three) == nil)
        #expect(try device.load() == [one])
        let before = try Data(contentsOf: file)
        let repeated = try fresh.reviewAppleFile(data, vocals: vocals)
        #expect(repeated.additions == 0 && repeated.duplicates == 2)
        #expect(try fresh.confirmAppleFile(repeated, vocals: vocals) == nil)
        #expect(try Data(contentsOf: file) == before)
        let export = try fresh.reviewAppleFile(vocals: vocals)
        let expected = try ManualBackup.encode([one, two, three])
        #expect(try fresh.confirmAppleFile(export, vocals: vocals) == expected)
    }

    @Test func rejectConflictsUnknownFormatsAndUnfinishedIDsBeforeMutation() throws {
        defer { cleanup() }
        let one = try score(), other = try score(), shared = try score()
        try device.save(one)
        try archive.replaceExchange([ExchangeRow(apple: shared)])
        let store = HistoryStore(root: root)
        let mixed = try ManualBackup.encode([other, score(one.id, correct: 2)])
        let reports = try HistoryReportFormat.json.encode([other])
        let exchange = try DirectionExchange.encode([ExchangeRow(apple: other)])
        let pending = root.appending(path: "direction-attempts")
        try FileManager.default.createDirectory(at: pending, withIntermediateDirectories: true)
        let stage = pending.appending(path: ".pending-v1")
        try Data([1]).write(to: stage)
        for data in [mixed, reports, exchange, Data("{}".utf8), Data(repeating: 32, count: ManualBackup.limit + 1),
                     try ManualBackup.encode([]), try ManualBackup.encode([shared])] {
            #expect(throws: (any Error).self) { try store.reviewAppleFile(data, vocals: vocals) }
        }
        let pause = try #require(PracticePause(bytes: Data("1:\(other.id.uuidString):1200:1".utf8)))
        try store.practicePause.save(pause)
        #expect(throws: ManualError.conflict) {
            try store.reviewAppleFile(ManualBackup.encode([other]), vocals: vocals)
        }
        #expect(try Data(contentsOf: stage) == Data([1]))
        #expect(try store.practicePause.load() == pause)
        #expect(store.entries == [one] && !store.storageError)
        #expect(try archive.applePreimage() == nil)
    }

    @Test func rejectChangedArchiveAndAccountScopeEvenAtEqualCounts() throws {
        defer { cleanup() }
        let first = try score(), replacement = try score(), new = try score()
        try archive.replace([first])
        let store = HistoryStore(root: root)
        let plan = try store.reviewAppleFile(ManualBackup.encode([new]), vocals: vocals)
        let export = try store.reviewAppleFile(vocals: vocals)
        try store.importManual([replacement], expected: [first])
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(plan, vocals: vocals) }
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(export, vocals: vocals) }
        let current = try store.reviewAppleFile(vocals: vocals)
        let external = try ManualBackup.encode([first, new])
        try external.write(to: file, options: .atomic)
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(current, vocals: vocals) }
        #expect(store.storageError && store.entries.isEmpty)
        #expect(try Data(contentsOf: file) == external)
    }

    @Test func pendingCollisionAndRevokedAccessRejectPreviouslyReviewedCopy() throws {
        defer { cleanup() }
        let suite = root.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let incoming = try score()
        let store = HistoryStore(root: root, defaults: defaults)
        let data = try ManualBackup.encode([incoming])
        let first = try store.reviewAppleFile(data, vocals: vocals)
        store.disable()
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(first, vocals: vocals) }
        let plan = try store.reviewAppleFile(data, vocals: vocals)
        try HistoryFolder(url: root.appending(path: "pending-fixture")).save(incoming)
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(plan, vocals: vocals) }
        #expect(try archive.applePreimage() == nil)
        #expect(store.entries.isEmpty)
    }

    @Test func deviceFilesAloneCanExceedTheBackupLimit() throws {
        defer { cleanup() }
        try FileManager.default.createDirectory(at: device.url, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        var ids = Set<UUID>()
        for _ in 0...ManualBackup.maxEntries {
            let item = try score()
            try encoder.encode(item).write(to: device.file(item.id), options: .withoutOverwriting)
            ids.insert(item.id)
        }
        let store = HistoryStore(root: root)
        #expect(store.entries.count == ManualBackup.maxEntries + 1)
        #expect(throws: ManualError.tooLarge) { try store.reviewAppleFile(vocals: vocals) }
        let incoming = try ManualBackup.encode([score()])
        #expect(throws: ManualError.tooLarge) { try store.reviewAppleFile(incoming, vocals: vocals) }
        #expect(!store.storageError && store.webRestoreToken != nil)
        #expect(Set(store.entries.map(\.id)) == ids)
        let diskIDs = Set(try device.load().map(\.id))
        #expect(diskIDs == ids)
        #expect(try archive.applePreimage() == nil)
    }

    @Test func overCapacityHistoryStaysVisibleAndUnchanged() throws {
        defer { cleanup() }
        let original = try score()
        try device.save(original)
        let imported = try (0..<ManualBackup.maxEntries).map { _ in try score() }
        try archive.replace(imported)
        let before = try Data(contentsOf: file)
        let store = HistoryStore(root: root)
        let ids = Set(store.entries.map(\.id))
        #expect(ids.count == ManualBackup.maxEntries + 1)
        #expect(throws: ManualError.tooLarge) { try store.reviewAppleFile(vocals: vocals) }
        let incoming = try ManualBackup.encode([score()])
        #expect(throws: ManualError.tooLarge) { try store.reviewAppleFile(incoming, vocals: vocals) }
        #expect(!store.storageError && store.webRestoreToken != nil)
        #expect(Set(store.entries.map(\.id)) == ids)
        #expect(try device.load() == [original])
        #expect(try Data(contentsOf: file) == before)
    }

    @Test func linkedSourceAndExtraDeviceFieldsBlockExport() throws {
        defer { cleanup() }
        let row = try score()
        try device.save(row)
        let store = HistoryStore(root: root)
        let path = device.file(row.id)
        let valid = try Data(contentsOf: path)
        let extra = valid.dropLast() + Data(",\"version\":1}".utf8)
        try extra.write(to: path, options: .atomic)
        #expect(throws: (any Error).self) { try store.reviewAppleFile(vocals: vocals) }
        try valid.write(to: path, options: .atomic)
        let fresh = HistoryStore(root: root)
        let review = try fresh.reviewAppleFile(vocals: vocals)
        let linked = root.appending(path: "source")
        try FileManager.default.moveItem(at: path, to: linked)
        try FileManager.default.createSymbolicLink(at: path, withDestinationURL: linked)
        #expect(throws: (any Error).self) { try fresh.confirmAppleFile(review, vocals: vocals) }
        #expect(try Data(contentsOf: linked) == valid)
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func readbackAndLateCollisionRollBackOrRetainRecoveryCopy() throws {
        defer { cleanup() }
        let one = try score(), two = try score()
        try archive.replace([one])
        let bytes = try Data(contentsOf: file)
        let store = HistoryStore(root: root)
        let plan = try store.reviewAppleFile(ManualBackup.encode([two]), vocals: vocals)
        store.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try store.confirmAppleFile(plan, vocals: vocals) }
        #expect(try Data(contentsOf: file) == bytes)
        #expect(store.entries == [one] && !store.storageError)
        let other = HistoryFolder(url: root.appending(path: "cache-late"))
        store.afterFilePublication = { try other.save(two) }
        #expect(throws: ManualError.conflict) { try store.confirmAppleFile(plan, vocals: vocals) }
        #expect(try Data(contentsOf: file) == bytes)
        let third = try store.reviewAppleFile(ManualBackup.encode([score()]), vocals: vocals)
        let destination = file
        let changed = Data("changed".utf8)
        store.afterFilePublication = { try changed.write(to: destination, options: .atomic) }
        #expect(throws: ManualError.uncertain) { try store.confirmAppleFile(third, vocals: vocals) }
        #expect(store.storageError && store.entries.isEmpty)
        #expect(try Data(contentsOf: file) == changed)
        let names = try FileManager.default.contentsOfDirectory(at: file.deletingLastPathComponent(), includingPropertiesForKeys: nil)
        #expect(names.contains { (try? Data(contentsOf: $0)) == bytes })
    }
    #endif
}
