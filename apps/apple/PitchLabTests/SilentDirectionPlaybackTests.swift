#if DEBUG
import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct SilentDirectionPlaybackTests {
    @Test func requiresMatchingLaunchAndHistoryIDs() {
        let id = UUID().uuidString
        let arguments = ["--pitchlab-silent-direction=" + id]
        #expect(SilentDirectionPlayback.sessionID(arguments: arguments, history: id) == id)
        #expect(SilentDirectionPlayback.sessionID(arguments: [], history: id) == nil)
        #expect(SilentDirectionPlayback.sessionID(arguments: arguments, history: nil) == nil)
        #expect(SilentDirectionPlayback.sessionID(arguments: arguments, history: UUID().uuidString) == nil)
        #expect(SilentDirectionPlayback.sessionID(arguments: ["--pitchlab-silent-direction=x"], history: "x") == nil)
    }

    @Test func expiredCompletionFails() {
        #expect(throws: SilentDirectionPlayback.Failure.timedOut) {
            try SilentDirectionPlayback.checkDeadline(elapsed: .seconds(4))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func interruptedAttemptCannotUnlockItsReplay() async throws {
        var round = try DirectionRound(mode: .practice, level: 700) { 0.4 }
        let firstToken = round.play()
        let first = try #require(firstToken)
        let pending = Task { try await SilentDirectionPlayback.waitForPair() }
        round.interrupt()
        pending.cancel()
        await #expect(throws: CancellationError.self) { try await pending.value }
        let replayToken = round.play()
        let replay = try #require(replayToken)
        round.finish(token: first, success: false, now: 50)
        #expect(round.phase == .playing)
        #expect(round.answered == 0)
        let start = ContinuousClock.now
        try await SilentDirectionPlayback.waitForPair()
        #expect(start.duration(to: .now) >= .seconds(1))
        round.finish(token: replay, success: true, now: 1100)
        #expect(round.phase == .waiting)
        round.answer(.higher, now: 1400)
        #expect(round.feedback?.responseTimeMs == 300)
        #expect(round.feedback?.replayCount == 1)
    }
}
#endif
