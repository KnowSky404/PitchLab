import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct PracticePauseTests {
    private func round(_ mode: DirectionMode = .practice, count: Int = 1) throws -> DirectionRound {
        var round = try DirectionRound(mode: mode, level: 700, random: { 0.5 })
        for _ in 0..<count {
            if round.phase == .answered { round.next() }
            let pending = round.play()
            let token = try #require(pending)
            round.finish(token: token, success: true, now: 0)
            round.answer(.higher, now: 123)
        }
        return round
    }

    @Test func acceptsOnlyAnsweredUnfinishedPractice() throws {
        let id = UUID()
        for attempt in [try round(.assessment), try round(count: 0), try round(count: 10)] {
            #expect(PracticePause(round: attempt, previous: 0, id: id) == nil)
        }
        var attempt = try round(count: 3)
        #expect(PracticePause(round: attempt, previous: 7, id: id) == nil)
        #expect(PracticePause(round: attempt, previous: -1, id: id) == nil)
        let pause = try #require(PracticePause(round: attempt, previous: 6, id: id))
        #expect(String(decoding: pause.bytes, as: UTF8.self) == "1:\(id.uuidString):700:9")
        attempt.next()
        _ = attempt.play()
        attempt.interrupt()
        #expect(PracticePause(round: attempt, previous: 0, id: id) == nil)
    }

    @Test func rejectsForeignVersionsCountsAndExtraData() {
        let id = UUID().uuidString
        for bytes in ["", "1:bad:700:1", "2:\(id):700:1", "1:\(id):700:01", "1:\(id):700:0",
                      "1:\(id):700:10", "1:\(id):999:1", "1:\(id):700:2:extra"] {
            #expect(PracticePause(bytes: Data(bytes.utf8)) == nil)
        }
    }

    @Test func survivesRestartWithoutEnteringHistoryOrTransferAndConsumesOnce() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let first = try #require(PracticePause(round: try round(), previous: 0, id: UUID()))
        let other = try #require(PracticePause(round: try round(), previous: 1, id: UUID()))
        #expect(try store.practicePause.load() == nil)
        try store.practicePause.save(first)
        let restored = HistoryStore(root: root)
        #expect(try restored.practicePause.load() == first)
        #expect(restored.entries.isEmpty)
        #expect(try restored.transferRows(.exchange).isEmpty)
        #expect(try restored.transferRows(.apple).isEmpty)
        #expect(throws: ManualError.conflict) { try store.practicePause.save(other) }
        #expect(throws: ManualError.conflict) { try restored.practicePause.consume(other) }
        try restored.practicePause.consume(first)
        #expect(try store.practicePause.load() == nil)
        try store.practicePause.save(other)
        #expect(throws: ManualError.conflict) { try restored.practicePause.consume(first) }
        #expect(try restored.practicePause.load() == other)
        try restored.practicePause.consume(other)
        #expect(try restored.practicePause.load() == nil)
    }

    @Test func publicationRetiresTheScoredRoundEvenIfVerificationFails() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        var active: DirectionRound? = try round()
        let session = try #require(active)
        let place = try #require(PracticePause(round: session, previous: 0, id: UUID()))
        do {
            try store.practicePause.save(place) {
                active = nil
                throw ManualError.invalid
            }
            Issue.record("Expected uncertain verification")
        } catch ManualError.uncertain {}
        #expect(active == nil)
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries.isEmpty)
        #expect(try reopened.practicePause.load() == place)
    }

    @Test func preservesUnrecognizedDataAndRejectsLinkedDirectory() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let folder = root.appending(path: "practice-pause")
        let elsewhere = root.appending(path: "other")
        try manager.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try manager.createSymbolicLink(at: folder, withDestinationURL: elsewhere)
        let pause = try #require(PracticePause(round: try round(), previous: 0, id: UUID()))
        let file = PracticePauseFile(root: root)
        #expect(throws: ManualError.invalid) { try file.save(pause) }
        #expect(try manager.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
        try manager.removeItem(at: folder)
        try manager.createDirectory(at: folder, withIntermediateDirectories: false)
        let unknown = Data(repeating: 42, count: 65)
        let path = folder.appending(path: "bookmark")
        try unknown.write(to: path)
        #expect(throws: ManualError.invalid) { try file.load() }
        #expect(throws: ManualError.invalid) { try file.save(pause) }
        #expect(throws: ManualError.invalid) { try file.consume(pause) }
        #expect(try Data(contentsOf: path) == unknown)
    }
}
