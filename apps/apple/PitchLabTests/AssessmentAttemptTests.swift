import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct AssessmentAttemptTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: HistoryStore { HistoryStore(root: root) }
    private var log: DirectionAttempts { store.attempts(for: .assessment) }
    private var file: URL { root.appending(path: "direction-assessments/progress") }
    private let id = UUID()

    private func clean() { try? FileManager.default.removeItem(at: root) }

    private func round(_ count: Int = 0, answer: DirectionAnswer = .lower) throws -> DirectionRound {
        var r = try DirectionRound(mode: .assessment, level: 400, random: { 0.4 })
        for _ in 0..<count {
            if r.phase == .answered { r.next() }
            let token = r.play()
            r.finish(token: try #require(token), success: true, now: 5)
            r.answer(answer, now: answer == .higher ? 926 : 88)
        }
        return r
    }

    private func entry(_ r: DirectionRound, other: UUID? = nil) throws -> DirectionAttempt {
        try #require(DirectionAttempt(r, id: other ?? id, started: 1_800_000_000, elapsed: 51, for: .assessment))
    }

    @Test func progressCannotRevealAnswersOrIndividualResponseTiming() throws {
        defer { clean() }
        let lower = try round(5)
        let higher = try round(5, answer: .higher)
        let snapshot = try entry(lower)
        #expect(try entry(higher) == snapshot)
        #expect(lower.result == nil && lower.feedback == nil)
        #expect(PracticePause(round: lower, previous: 0, id: id) == nil)
        #expect(DirectionAttempt(lower, id: id, started: 0, elapsed: 0) == nil)
        try log.replace(nil, with: snapshot)
        #expect(try String(contentsOf: file, encoding: .utf8) == "1\n\(id.uuidString):1800000000:assessment:400:incomplete:5:5:0:51")
        #expect(try store.unfinished(.assessment).rows == [snapshot])
        #expect(snapshot.omissions == 15)
        #expect(try store.unfinished(.practice).rows.isEmpty)
        #expect(try store.manualRows().isEmpty)
        #expect(store.entries.isEmpty && store.sharedHistory.isEmpty)
        #expect(try store.practicePause.load() == nil)
    }

    @Test func pendingHeardAndInterruptedRemainUnscored() throws {
        defer { clean() }
        var r = try round(1)
        r.next()
        let token = r.play()
        let playing = try entry(r)
        try log.replace(nil, with: playing)
        #expect(playing.valid == 1 && playing.invalid == 1 && playing.omissions == 19)
        r.finish(token: try #require(token), success: true, now: 9)
        let waiting = try entry(r)
        try log.replace(playing, with: waiting)
        #expect(try store.unfinished(.assessment).rows == [waiting])
        #expect(waiting.valid == 2 && waiting.invalid == 0 && waiting.omissions == 19)
        r.interrupt(leavingForeground: true)
        let left = try entry(r)
        try log.replace(waiting, with: left)
        #expect(left.status == .abandoned && left.valid == 1 && left.invalid == 1 && left.omissions == 19)
        #expect(!r.canPlay && r.result == nil)
        r.answer(.higher, now: 100)
        #expect(try entry(r) == left)
        #expect(!store.record(r, id: id))
        #expect(try store.unfinished(.assessment).rows == [left])
        #expect(throws: (any Error).self) { try log.replace(waiting, with: nil) }
        try log.replace(left, with: nil)
        #expect(try store.unfinished(.assessment).rows.isEmpty)
    }

    @Test func cancellationAndPlaybackFailureNeverOfferRetryOrCreateScore() throws {
        defer { clean() }
        var r = try round()
        let pending = r.play()
        let token = try #require(pending)
        var cancelled = r
        cancelled.end(cancellingPlayback: true)
        cancelled.finish(token: token, success: true, now: 3)
        r.finish(token: token, success: false, now: 4)
        let invalid = try entry(r)
        #expect(try entry(cancelled) == invalid)
        #expect(!r.canPlay && !cancelled.canPlay && invalid.status == .invalid)
        #expect(invalid.answered == 0 && invalid.omissions == 20 && invalid.invalid == 1)
        try log.replace(nil, with: invalid)
        #expect(try store.unfinished(.assessment).rows == [invalid])
        #expect(store.entries.isEmpty)
    }

    @Test func completeAssessmentRetiresOnlyItsVerifiedCheckpoint() throws {
        defer { clean() }
        var r = try round(19)
        r.next()
        let pending = r.play()
        r.finish(token: try #require(pending), success: true, now: 9)
        let final = try entry(r)
        try log.replace(nil, with: final)
        let other = try entry(round(2), other: UUID())
        try log.replace(nil, with: other)
        #expect(try store.unfinished(.assessment).rows == [other, final])
        r.answer(.lower, now: 60)
        #expect(DirectionAttempt(r, id: id, started: 0, elapsed: 0, for: .assessment) == nil)
        #expect(store.record(r, id: id))
        #expect(try store.unfinished(.assessment).rows == [other])
        #expect(try log.load() == [other])
        #expect(store.entries.map(\.id) == [id])
    }

    @Test func modeMismatchAndMalformedMetadataAreIsolated() throws {
        defer { clean() }
        var r = try DirectionRound(mode: .practice, level: 400, random: { 0.4 })
        _ = r.play()
        let practice = try #require(DirectionAttempt(r, id: UUID(), started: 0, elapsed: 0))
        let practiceLog = store.attempts(for: .practice)
        try practiceLog.replace(nil, with: practice)
        let assessment = try entry(round(9))
        try log.replace(nil, with: assessment)
        #expect(throws: (any Error).self) { try log.replace(nil, with: practice) }
        #expect(throws: (any Error).self) { try practiceLog.replace(nil, with: assessment) }
        let prefix = "1\n\(id.uuidString):1800000000:assessment:400:"
        for bad in ["1\n" + practice.line, "1\n" + assessment.line + ":answer", prefix + "completed:20:20:0:0",
                    prefix + "incomplete:20:20:0:9", prefix + "invalid:19:19:0:3", prefix + "abandoned:7:8:0:9"] {
            try Data(bad.utf8).write(to: file)
            #expect(throws: (any Error).self) { try store.unfinished(.assessment) }
            #expect(throws: (any Error).self) { try log.replace(assessment, with: nil) }
            #expect(try String(contentsOf: file, encoding: .utf8) == bad)
            #expect(try store.unfinished(.practice).rows == [practice])
        }
    }
}
