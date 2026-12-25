import Foundation
import Testing
@testable import PitchLab

@MainActor
struct DirectionFileImportTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var folder: URL { root.appending(path: "manual") }
    private var path: URL { folder.appending(path: DirectionExchange.filename) }
    private func cleanup() { try? FileManager.default.removeItem(at: root) }

    private func fixture() throws -> [ExchangeRow] {
        let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let url = here.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        return try DirectionExchange.decode(Data(contentsOf: url))
    }

    @Test func twoCommitsPreservePriorRowsAndRoundTripAfterRelaunch() throws {
        defer { cleanup() }
        let rows = try fixture()
        let store = HistoryStore(root: root)
        let first = try DirectionImportReview(rows: [rows[0]], history: store)
        #expect(!FileManager.default.fileExists(atPath: path.path))
        #expect(first.additions == 1 && first.duplicates == 0)
        try first.confirm(history: store)
        let second = try DirectionImportReview(rows: rows, history: store)
        #expect(second.additions == 1 && second.duplicates == 1)
        #expect(second.appleCount == 1 && second.webCount == 1)
        try second.confirm(history: store)
        let restarted = HistoryStore(root: root)
        #expect(restarted.entries.isEmpty)
        #expect(restarted.sharedHistory.count == 2)
        let exported = try DirectionFileReview(history: restarted).confirmedData(history: restarted)
        #expect(try exported == DirectionExchange.encode(rows))
        let third = try DirectionImportReview(rows: rows, history: restarted)
        #expect(third.additions == 0 && third.duplicates == 2)
        try third.confirm(history: restarted)
        #expect(try Data(contentsOf: path) == exported)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [DirectionExchange.filename])
    }

    @Test func staleDestinationAndCollisionLeaveAllFilesUnchanged() throws {
        defer { cleanup() }
        let rows = try fixture()
        let store = HistoryStore(root: root)
        let plan = try DirectionImportReview(rows: rows, history: store)
        try ManualArchive(root: root).replaceExchange([rows[1]])
        #expect(throws: ManualError.conflict) { try plan.confirm(history: store) }
        let original = try Data(contentsOf: path)
        let restarted = HistoryStore(root: root)
        let next = try DirectionImportReview(rows: rows, history: restarted)
        try HistoryFolder(url: root.appending(path: "pending-example")).save(rows[0].appleEntry())
        #expect(throws: ManualError.conflict) { try next.confirm(history: restarted) }
        #expect(try Data(contentsOf: path) == original)
        #expect(restarted.sharedHistory == [rows[1]])
    }

    @Test func duplicateInputsAndConflictingIDsNeverPartiallyImport() throws {
        defer { cleanup() }
        let rows = try fixture()
        let entry = try rows[0].appleEntry()
        try HistoryFolder(url: root.appending(path: "device")).save(entry)
        let store = HistoryStore(root: root)
        let changed = try #require(HistoryEntry(id: entry.id, completedAt: entry.completedAt,
                                                mode: entry.mode, level: entry.level, correct: 0))
        let conflict = try ExchangeRow(apple: changed)
        #expect(throws: ManualError.conflict) { try DirectionImportReview(rows: [rows[1], conflict], history: store) }
        #expect(throws: ManualError.invalid) { try DirectionImportReview(rows: [rows[1], rows[1]], history: store) }
        #expect(store.sharedHistory.isEmpty && store.entries == [entry])
        #expect(!FileManager.default.fileExists(atPath: path.path))
    }

    @Test func linkedArchivePathsFailClosed() throws {
        defer { cleanup() }
        let manager = FileManager.default
        let rows = try fixture()
        let store = HistoryStore(root: root)
        let plan = try DirectionImportReview(rows: rows, history: store)
        let scratch = root.appending(path: "elsewhere")
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: folder, withDestinationURL: scratch)
        #expect(throws: ManualError.invalid) { try plan.confirm(history: store) }
        #expect(try manager.contentsOfDirectory(atPath: scratch.path).isEmpty)
        try manager.removeItem(at: folder)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        let other = scratch.appending(path: "missing")
        try manager.createSymbolicLink(at: path, withDestinationURL: other)
        #expect(throws: (any Error).self) { try plan.confirm(history: store) }
        #expect(!manager.fileExists(atPath: other.path))
        #expect(try manager.destinationOfSymbolicLink(atPath: path.path) == other.path)
        #expect(store.sharedHistory.isEmpty)
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func postPublicationFailureRestoresVerifiedPriorContent() throws {
        defer { cleanup() }
        let rows = try fixture()
        let store = HistoryStore(root: root)
        store.afterFilePublication = { throw ManualError.invalid }
        let first = try DirectionImportReview(rows: rows, history: store)
        #expect(throws: ManualError.invalid) { try first.confirm(history: store) }
        #expect(!FileManager.default.fileExists(atPath: path.path))
        #expect(!store.exchangeError && store.sharedHistory.isEmpty)

        store.afterFilePublication = nil
        try DirectionImportReview(rows: [rows[1]], history: store).confirm(history: store)
        let original = try Data(contentsOf: path)
        store.afterFilePublication = { throw ManualError.invalid }
        let second = try DirectionImportReview(rows: rows, history: store)
        #expect(throws: ManualError.invalid) { try second.confirm(history: store) }
        #expect(try Data(contentsOf: path) == original)
        #expect(!store.exchangeError && store.sharedHistory == [rows[1]])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [DirectionExchange.filename])
    }

    @Test func replacementDuringReadbackKeepsRecoveryCopyAndHidesCachedHistory() throws {
        defer { cleanup() }
        let rows = try fixture()
        let store = HistoryStore(root: root)
        try DirectionImportReview(rows: [rows[0]], history: store).confirm(history: store)
        let before = try Data(contentsOf: path)
        let destination = path
        let independent = Data("external change".utf8)
        store.afterFilePublication = { try independent.write(to: destination, options: .atomic) }
        let plan = try DirectionImportReview(rows: rows, history: store)
        #expect(throws: ManualError.uncertain) { try plan.confirm(history: store) }
        #expect(store.exchangeError && store.sharedHistory.isEmpty)
        #expect(throws: ManualError.conflict) { try DirectionFileReview(history: store) }
        #expect(try Data(contentsOf: path) == independent)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let recovery = try #require(files.first { $0.hasPrefix(".direction-") })
        #expect(try Data(contentsOf: folder.appending(path: recovery)) == before)
    }
    #endif
}
