import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct DirectionPracticeTimingTests {
    @Test func practiceUsesFinalPlaybackAndRoundsOnlyAfterAggregating() throws {
        var round = try DirectionRound(mode: .practice, level: 700) { 0.4 }
        let durations = [900, 100, 120, 150, 200, 201, 210, 220, 230, 144]
        for (index, duration) in durations.enumerated() {
            #expect(DirectionPracticeTiming(mode: round.mode, result: round.result) == nil)
            let end = Double(index + 1) * 5_000
            if index == 0 {
                let firstToken = round.play()
                let first = try #require(firstToken)
                round.finish(token: first, success: true, now: end - 1_200)
            }
            let attempt = round.play()
            let token = try #require(attempt)
            round.finish(token: token, success: true, now: end)
            round.answer(.higher, now: end + Double(duration))
            round.next()
        }
        let result = try #require(round.result)
        #expect(result.correct == 5)
        #expect(result.meanMs == 247.5)
        #expect(result.medianMs == 200.5)
        let timing = try #require(DirectionPracticeTiming(mode: round.mode, result: result))
        #expect(timing.mean == "248 ms")
        #expect(timing.median == "201 ms")
        #expect(DirectionPracticeTiming(mode: .assessment, result: result) == nil)
    }
}
