import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct DirectionAttemptTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: HistoryStore { HistoryStore(root: root) }
    private var log: DirectionAttempts { DirectionAttempts(root: root) }
    private var file: URL { root.appending(path: "direction-attempts/progress") }
    private let id = UUID()
    private func clean() { try? FileManager.default.removeItem(at: root) }

    private func round(_ mode: DirectionMode = .practice, answered: Int = 0) throws -> DirectionRound {
        var value = try DirectionRound(mode: mode, level: 700, random: { 0.5 })
        for i in 0..<answered {
            if i > 0 { value.next() }
            let token = value.play()
            value.finish(token: try #require(token), success: true, now: 0)
            value.answer(.lower, now: 81)
        }
        return value
    }

    private func row(_ round: DirectionRound, other: UUID? = nil, elapsed: Int64 = 2) throws -> DirectionAttempt {
        try #require(DirectionAttempt(round, id: other ?? id, started: 1_800_000_000, elapsed: elapsed))
    }

    @Test func restartAfterEveryPhaseCountsReplayOnlyOnce() throws {
        defer { clean() }
        var r = try round()
        let first = r.play()
        let playing = try row(r)
        try log.replace(nil, with: playing)
        #expect(try store.unfinished(.practice).rows == [playing])
        #expect(playing.valid == 0 && playing.invalid == 1 && playing.omissions == 10)
        r.finish(token: try #require(first), success: true, now: 0)
        let waiting = try row(r)
        try log.replace(playing, with: waiting)
        #expect(try store.unfinished(.practice).rows == [waiting])
        #expect(waiting.valid == 1 && waiting.invalid == 0 && waiting.omissions == 10)
        let second = r.play()
        try log.replace(waiting, with: playing)
        r.finish(token: try #require(first), success: true, now: 99)
        #expect(try row(r) == playing)
        r.finish(token: try #require(second), success: true, now: 110)
        r.answer(.higher, now: 333)
        let answered = try row(r, elapsed: 4)
        try log.replace(playing, with: answered)
        #expect(try store.unfinished(.practice).rows == [answered])
        #expect(try String(contentsOf: file, encoding: .utf8) == "1\n\(id.uuidString):1800000000:practice:700:incomplete:1:1:0:4")
        #expect(try store.manualRows().isEmpty)
        #expect(store.entries.isEmpty && store.sharedHistory.isEmpty)
        #expect(try store.practicePause.load() == nil)
    }

    @Test func cancellationAndAbandonmentStayDistinct() throws {
        defer { clean() }
        var r = try round(answered: 1)
        r.next()
        _ = r.play()
        r.interrupt()
        #expect(try row(r).status == .incomplete)
        _ = r.play()
        var cancelled = r
        cancelled.end(cancellingPlayback: true)
        r.end()
        let invalid = try row(cancelled)
        let left = try row(r, other: UUID())
        #expect(invalid.status == .invalid && left.status == .abandoned)
        for saved in [invalid, left] {
            #expect(saved.valid == 1 && saved.invalid == 1 && saved.omissions == 9)
            try log.replace(nil, with: saved)
        }
        #expect(try store.unfinished(.practice).rows == [left, invalid])
        #expect(store.entries.isEmpty)
        #expect(throws: (any Error).self) { try log.replace(left, with: invalid) }
        try log.replace(left, with: nil)
        #expect(try log.load() == [invalid])
    }

    @Test func practiceDefaultExcludesAssessmentsEmptyAndCompleted() throws {
        for value in [try round(), try round(.assessment, answered: 1), try round(answered: 10)] {
            #expect(DirectionAttempt(value, id: id, started: 0, elapsed: 0) == nil)
        }
    }

    @Test func publicationRecoverySuppressesOnlyVerifiedDeviceCompletion() throws {
        defer { clean() }
        var r = try round(answered: 9)
        r.next()
        let token = r.play()
        r.finish(token: try #require(token), success: true, now: 55)
        let pending = try row(r)
        try log.replace(nil, with: pending)
        #expect(try store.unfinished(.practice).rows == [pending])
        r.answer(.higher, now: 110)
        #expect(store.record(r, id: id))
        #expect(try store.unfinished(.practice).rows.isEmpty)
        #expect(try log.load().isEmpty)
        #expect(try store.manualRows().map(\.id) == [id])
        #expect(try store.unfinished(.practice).rows.isEmpty)
    }

    @Test func failedUpdateRetainsOldValueForCompletionButNeverResurrectsDeletion() throws {
        defer { clean() }
        let first = try row(round(answered: 2))
        let second = try row(round(answered: 3))
        var writer = AttemptWriter()
        try writer.update(first, in: log)
        #expect(try log.load().isEmpty)
        try writer.update(first, begin: true, in: log)
        let backup = root.appending(path: "offline")
        try FileManager.default.moveItem(at: file, to: backup)
        do {
            try writer.update(second, in: log)
            Issue.record("A missing checkpoint must not be inserted again")
        } catch {}
        #expect(writer.checkpoint == first)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.moveItem(at: backup, to: file)
        #expect(try store.record(round(answered: 10), id: id))
        let recovered = try store.unfinished(.practice)
        #expect(recovered.rows == [first] && recovered.conflicts == [id])
        try writer.update(nil, in: log)
        #expect(try store.unfinished(.practice).rows.isEmpty)
        #expect(try store.manualRows().map(\.id) == [id])
    }

    @Test func conflictingCompletionDoesNotReconcileOrOverwrite() throws {
        defer { clean() }
        let partial = try row(round(answered: 2))
        try log.replace(nil, with: partial)
        #expect(try store.record(round(.assessment, answered: 20), id: id))
        let other = try row(round(answered: 1), other: UUID())
        try log.replace(nil, with: other)
        let list = try store.unfinished(.practice)
        #expect(list.conflicts == [id])
        #expect(list.rows == [other, partial])
        try log.replace(partial, with: nil)
        #expect(try store.unfinished(.practice) == AttemptList(rows: [other]))
        #expect(store.entries.first?.mode == .assessment)
    }

    @Test func changedDeletedAndDuplicateCheckpointsCannotBeReplaced() throws {
        defer { clean() }
        let first = try row(round(answered: 1))
        let next = try row(round(answered: 2))
        try log.replace(nil, with: first)
        #expect(throws: (any Error).self) { try log.replace(nil, with: first) }
        try log.replace(first, with: next)
        #expect(throws: (any Error).self) { try log.replace(first, with: nil) }
        #expect(try log.load() == [next])
        try log.replace(next, with: nil)
        #expect(throws: (any Error).self) { try log.replace(next, with: next) }
        #expect(try log.load().isEmpty)
    }

    @Test func fullDeviceLogDoesNotEvictAndRemovalPreservesOtherData() throws {
        defer { clean() }
        let r = try round(answered: 1)
        let bookmark = try #require(PracticePause(round: r, previous: 0, id: UUID()))
        try store.practicePause.save(bookmark)
        let completed = UUID()
        #expect(try store.record(round(answered: 10), id: completed))
        for _ in 0..<DirectionAttempts.capacity { try log.replace(nil, with: row(r, other: UUID())) }
        let full = try log.load()
        #expect(full.count == DirectionAttempts.capacity)
        #expect(throws: (any Error).self) { try log.replace(nil, with: row(r)) }
        #expect(try log.load() == full)
        for saved in full { try log.replace(saved, with: nil) }
        #expect(try store.practicePause.load() == bookmark)
        #expect(try store.manualRows().map(\.id) == [completed])
    }

    @Test func malformedAndOversizedFilesArePreserved() throws {
        defer { clean() }
        let entry = try row(round(answered: 1))
        try log.replace(nil, with: entry)
        let prefix = "1\n\(id.uuidString):1800000000:practice:700:"
        for bad in ["", "2", "1\n\(entry.line)\n\(entry.line)", prefix + "invalid:1:1:0:1",
                    prefix + "abandoned:1:2:0:1", prefix + "incomplete:0:0:0:0", prefix + "completed:10:10:0:5",
                    prefix + "incomplete:1:1:1:-1", prefix + "incomplete:01:1:0:2", prefix + "incomplete:1:1:0:2:extra",
                    "1\n" + entry.line.replacingOccurrences(of: "practice", with: "assessment"), String(repeating: "x", count: 4097)] {
            let bytes = Data(bad.utf8)
            try bytes.write(to: file)
            #expect(throws: (any Error).self) { try log.replace(entry, with: nil) }
            #expect(try Data(contentsOf: file) == bytes)
        }
    }

    @Test func restartDiscardsOnlyOwnedStageAndNeverRecoversAnUnpublishedCopy() throws {
        defer { clean() }
        let first = try row(round(answered: 1))
        let second = try row(round(answered: 2))
        try log.replace(nil, with: first)
        let folder = file.deletingLastPathComponent()
        let pending = folder.appending(path: ".pending-v1")
        let unrelated = folder.appending(path: "other")
        try Data([42]).write(to: unrelated)
        let bytes = Data(("1\n" + second.line).utf8)
        try bytes.write(to: pending)
        #expect(try store.unfinished(.practice).rows == [first])
        #expect(!FileManager.default.fileExists(atPath: pending.path))
        try Data(bytes.prefix(12)).write(to: pending)
        try log.replace(first, with: nil)
        #expect(try Data(contentsOf: file) == Data("1".utf8))
        #expect(!FileManager.default.fileExists(atPath: pending.path))
        try FileManager.default.removeItem(at: file)
        try bytes.write(to: pending)
        #expect(try store.unfinished(.practice).rows.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: pending.path))
        #expect(try Data(contentsOf: unrelated) == Data([42]))
    }

    @Test func refusesLinkedStageAndPreservesPublishedRecords() throws {
        defer { clean() }
        let first = try row(round(answered: 1))
        try log.replace(nil, with: first)
        let pending = file.deletingLastPathComponent().appending(path: ".pending-v1")
        try FileManager.default.createSymbolicLink(at: pending, withDestinationURL: file)
        #expect(throws: (any Error).self) { try log.replace(first, with: nil) }
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: pending.path) == file.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == "1\n" + first.line)
    }

    @Test func linkedArchiveDoesNotReachAnotherFile() throws {
        defer { clean() }
        let entry = try row(round(answered: 1))
        try log.replace(nil, with: entry)
        let target = root.appending(path: "other")
        try FileManager.default.moveItem(at: file, to: target)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(throws: (any Error).self) { try log.replace(entry, with: nil) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "1\n" + entry.line)
    }
}
