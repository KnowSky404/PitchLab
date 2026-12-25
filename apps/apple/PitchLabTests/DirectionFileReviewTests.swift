import Foundation
import Testing
@testable import PitchLab

@MainActor
struct DirectionFileReviewTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private func cleanup() { try? FileManager.default.removeItem(at: root) }

    private func sample() throws -> [ExchangeRow] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let url = folder.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        return try DirectionExchange.decode(Data(contentsOf: url))
    }

    @Test func reexportsOriginalWebTrialsAndDeviceSummaryWithoutMutatingHistory() throws {
        defer { cleanup() }
        let fixture = try sample()
        let apple = try fixture[0].appleEntry()
        try HistoryFolder(url: root.appending(path: "device")).save(apple)
        let manual = ManualArchive(root: root)
        try manual.replaceExchange([fixture[1]])
        let store = HistoryStore(root: root)
        let plan = try DirectionFileReview(history: store)
        #expect(plan.appleCount == 1)
        #expect(plan.webCount == 1)
        let bytes = try plan.confirmedData(history: store)
        let decoded = try DirectionExchange.decode(bytes)
        #expect(decoded == fixture)
        #expect(try manual.loadExchange() == [fixture[1]])
        #expect(try manual.load().isEmpty)
        let restarted = HistoryStore(root: root)
        #expect(restarted.entries == [apple])
        #expect(restarted.sharedHistory == [fixture[1]])
    }

    @Test func rejectChangedScoreWithUnchangedCountsAndCorruptExchange() throws {
        defer { cleanup() }
        let fixture = try sample()
        let original = try fixture[0].appleEntry()
        let archive = ManualArchive(root: root)
        try archive.replace([original])
        let store = HistoryStore(root: root)
        let plan = try DirectionFileReview(history: store)
        let replacement = try #require(HistoryEntry(
            id: original.id, completedAt: original.completedAt, mode: original.mode,
            level: original.level, correct: original.correct - 1
        ))
        try archive.replace([replacement])
        #expect(throws: ManualError.conflict) { try plan.confirmedData(history: store) }
        let broken = root.appending(path: "manual").appending(path: DirectionExchange.filename)
        try Data("{}".utf8).write(to: broken)
        let next = HistoryStore(root: root)
        #expect(throws: ManualError.conflict) { try DirectionFileReview(history: next) }
        #expect(try Data(contentsOf: broken) == Data("{}".utf8))
    }

    @Test func excludesAccountRowsAndFailsClosedOnLateCollision() throws {
        defer { cleanup() }
        let fixture = try sample()
        let apple = try fixture[0].appleEntry()
        let pending = HistoryFolder(url: root.appending(path: "pending-example"))
        try pending.save(apple)
        let store = HistoryStore(root: root)
        #expect(throws: ManualError.invalid) { try DirectionFileReview(history: store) }
        try store.importExchange([fixture[1]], expected: [])
        let plan = try DirectionFileReview(history: store)
        let decoded = try DirectionExchange.decode(plan.confirmedData(history: store))
        #expect(decoded == [fixture[1]])
        let cache = root.appending(path: "cache-example")
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("private".utf8).write(to: cache.appending(path: fixture[1].id + ".json"))
        #expect(throws: ManualError.conflict) { try plan.confirmedData(history: store) }
    }
}
