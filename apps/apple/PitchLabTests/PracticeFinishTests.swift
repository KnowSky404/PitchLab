import PitchLabCore
import Testing
@testable import PitchLab

struct PracticeFinishTests {
    @Test(arguments: [0.0, 0.95], [DirectionAnswer.higher, .lower])
    func cueFollowsTheLastPlayedPair(_ draw: Double, _ answer: DirectionAnswer) throws {
        var round = try DirectionRound(mode: .practice, level: 700) { draw }
        for index in 1...10 {
            #expect(round.practiceFinishDirection == nil)
            if index == 10 {
                let attempt = round.play()
                let stale = try #require(attempt)
                round.interrupt()
                round.finish(token: stale, success: true, now: 0)
                round.answer(answer, now: 1)
                #expect(round.practiceFinishDirection == nil)
            }
            let attempt = round.play()
            let token = try #require(attempt)
            round.finish(token: token, success: true, now: Double(index) * 2000)
            #expect(round.practiceFinishDirection == nil)
            round.answer(answer, now: Double(index) * 2000 + 100)
            if index < 10 {
                #expect(round.practiceFinishDirection == nil)
                round.next()
            }
        }
        // The first shuffle draw puts the first or last interval at position ten.
        let expected: DirectionAnswer = draw == 0 ? .higher : .lower
        #expect(round.practiceFinishDirection == expected)
        #expect(round.feedback?.correct == (answer == expected))
        #expect(round.result?.correct == 5)
    }

    @Test func assessmentNeverOffersAnImitation() throws {
        var round = try DirectionRound(mode: .assessment, level: 700) { 0.5 }
        for index in 1...20 {
            let attempt = round.play()
            let token = try #require(attempt)
            round.finish(token: token, success: true, now: Double(index) * 2000)
            round.answer(.lower, now: Double(index) * 2000 + 100)
            #expect(round.practiceFinishDirection == nil)
            round.next()
        }
        #expect(round.result?.answered == 20)
    }

    @Test(arguments: [false, true])
    func noCueOnEarlyExit(_ playing: Bool) throws {
        var round = try DirectionRound(mode: .practice, level: 700) { 0.5 }
        if playing { _ = round.play() }
        round.end(cancellingPlayback: playing)
        #expect(round.status == (playing ? .invalid : .abandoned))
        #expect(round.practiceFinishDirection == nil)
    }
}
