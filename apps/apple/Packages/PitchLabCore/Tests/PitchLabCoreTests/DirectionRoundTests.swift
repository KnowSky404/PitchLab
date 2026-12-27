import Foundation
@testable import PitchLabCore
import Testing

struct DirectionRoundTests {
    private func startPlayback(_ round: inout DirectionRound) throws -> UUID {
        let token = round.play()
        return try #require(token)
    }

    private func completePlayback(_ round: inout DirectionRound, at time: Double) throws {
        let token = try startPlayback(&round)
        round.finish(token: token, success: true, now: time)
        #expect(round.phase == .waiting)
    }

    @Test(arguments: DirectionRound.levels, DirectionMode.allCases)
    func balancedPairs(level: Int, mode: DirectionMode) throws {
        let count = mode == .practice ? 10 : 20
        let ratio = pow(2, Double(level) / 1200)
        for draw in [0, 0.5, Double(1).nextDown] {
            var round = try DirectionRound(mode: mode, level: level) { draw }
            #expect(round.trialCount == count)
            var increases = 0
            for index in 1...count {
                #expect(round.index == index)
                let pair = round.current
                #expect((110...880).contains(pair.firstHz))
                #expect((110...880).contains(pair.secondHz))
                #expect(pair.firstHz >= 110 * ratio - 1e-9)
                #expect(pair.firstHz <= 880 / ratio + 1e-9)
                let higher = pair.secondHz > pair.firstHz
                if higher { increases += 1 }
                #expect(pair.signedCents == (higher ? level : -level))
                let measured = 1200 * log2(pair.secondHz / pair.firstHz)
                #expect(abs(measured - Double(pair.signedCents)) < 1e-8)
                try completePlayback(&round, at: Double(index))
                round.answer(higher ? .higher : .lower, now: Double(index))
                round.next()
            }
            #expect(increases == count / 2)
            #expect(round.status == .completed)
            #expect(round.validPairs == count && round.invalidPairs == 0)
            #expect(round.result?.correct == count)
            #expect(round.index == count)
        }
    }

    @Test func projectsOnlyCompletedPracticeWithOriginalPairsAndResponses() throws {
        var round = try DirectionRound(mode: .practice, level: 100) { 0.4 }
        var played: [DirectionRound.Pair] = []
        #expect(round.completedPracticeTrials == nil)
        for index in 1...10 {
            played.append(round.current)
            let time = Double(index * 1000)
            try completePlayback(&round, at: time)
            if index == 1 { try completePlayback(&round, at: time + 100) }
            round.answer(.higher, now: time + (index == 1 ? 125 : 25))
            if index != 10 {
                #expect(round.completedPracticeTrials == nil)
                round.next()
            }
        }
        let projected = try #require(round.completedPracticeTrials)
        #expect(projected.map(\.id) == Array(1...10))
        #expect(projected.map(\.pair) == played)
        #expect(round.completedAnswerTrials?.map(\.pair) == played)
        #expect(projected.map { $0.feedback.direction } == played.map(\.direction))
        #expect(projected.allSatisfy { $0.feedback.response == .higher && $0.feedback.responseTimeMs == 25 })
        #expect(projected.map { $0.feedback.replayCount } == [1] + Array(repeating: 0, count: 9))
        #expect(projected.count { $0.feedback.correct } == round.result?.correct)
    }

    @Test func excludesEndedPracticeAndCompletedAssessment() throws {
        var aborted = try DirectionRound(mode: .practice, level: 100) { 0.5 }
        try completePlayback(&aborted, at: 0)
        aborted.answer(.higher, now: 100)
        aborted.end()
        #expect(aborted.completedPracticeTrials == nil)
        #expect(aborted.completedAnswerTrials == nil)

        var assessment = try DirectionRound(mode: .assessment, level: 100) { 0.5 }
        for _ in 1...20 {
            try completePlayback(&assessment, at: 0)
            #expect(assessment.completedAnswerTrials == nil)
            assessment.answer(.higher, now: 100)
            #expect(assessment.feedback == nil)
            #expect(assessment.completedPracticeTrials == nil)
            assessment.next()
        }
        #expect(assessment.result?.answered == 20)
        let answers = try #require(assessment.completedAnswerTrials)
        #expect(answers.map(\.id) == Array(1...20))
        #expect(answers.count { $0.feedback.correct } == assessment.result?.correct)
    }

    @Test func interruptedPracticeCanScoreButNotRetainAnswers() throws {
        var round = try DirectionRound(mode: .practice, level: 200) { 0.25 }
        _ = round.play()
        round.interrupt()
        for _ in 1...10 {
            try completePlayback(&round, at: 0)
            round.answer(.higher, now: 100)
            round.next()
        }
        #expect(round.result?.correct == 5)
        #expect(round.completedPracticeTrials?.count == 10)
        #expect(round.completedAnswerTrials == nil)
    }

    @Test func sharedLogUniformSupport() throws {
        // For 100...1600 Hz at one octave, the common support is 200...800.
        // The midpoint draw must produce the geometric mean of 400 Hz.
        func make(shuffle: Double) throws -> DirectionRound {
            var draw = -9
            return try DirectionRound(mode: .practice, level: 1200, minHz: 100, maxHz: 1600) {
                defer { draw += 1 }
                return draw < 0 ? shuffle : Double(draw) / 10
            }
        }
        var first = try make(shuffle: 0)
        var second = try make(shuffle: 0.99)
        var changed = false
        for i in 0..<10 {
            if first.current.direction != second.current.direction { changed = true }
            #expect(first.current.firstHz == second.current.firstHz)
            #expect(abs(first.current.firstHz - 200 * pow(4, Double(i) / 10)) < 1e-9)
            if i == 5 { #expect(first.current.firstHz == 400) }
            try completePlayback(&first, at: Double(i))
            try completePlayback(&second, at: Double(i))
            first.answer(.higher, now: Double(i))
            second.answer(.higher, now: Double(i))
            first.next()
            second.next()
        }
        #expect(changed)
    }

    @Test func rejectInvalidParameters() {
        #expect(DirectionRound.levels == [1200, 700, 400, 200, 100, 50, 25, 10])
        for level in [0, 1, -100, 300, 1201] {
            #expect(throws: DirectionRound.GenerationError.invalidLevel) {
                try DirectionRound(mode: .practice, level: level)
            }
        }
        for invalid in [Double.nan, .infinity, -.infinity, 0, -1] {
            #expect(throws: DirectionRound.GenerationError.invalidRange) {
                try DirectionRound(mode: .practice, level: 100, minHz: invalid)
            }
            #expect(throws: DirectionRound.GenerationError.invalidRange) {
                try DirectionRound(mode: .practice, level: 100, maxHz: invalid)
            }
        }
        for maximum in [50, 110, 439, 440] {
            #expect(throws: DirectionRound.GenerationError.invalidRange) {
                try DirectionRound(mode: .practice, level: 1200, maxHz: Double(maximum))
            }
        }
        for invalid in [Double.nan, .infinity, -0.01, 1] {
            #expect(throws: DirectionRound.GenerationError.invalidDraw) {
                try DirectionRound(mode: .assessment, level: 10) { invalid }
            }
        }
    }

    @Test func replayRestartsTimingWithoutChangingThePair() throws {
        var round = try DirectionRound(mode: .practice, level: 50) { 0.8 }
        let original = round.current
        #expect(round.statistics == nil)
        #expect(round.feedback == nil)
        round.answer(.higher, now: 0)
        round.next()
        #expect(round.phase == .ready)
        let first = try startPlayback(&round)
        let duplicate = round.play()
        #expect(duplicate == nil)
        round.answer(.higher, now: 100)
        #expect(round.answered == 0)
        round.finish(token: first, success: true, now: 1000)

        let replay = try startPlayback(&round)
        round.finish(token: first, success: true, now: 1100)
        round.answer(.higher, now: 1200)
        #expect(round.phase == .playing)
        round.finish(token: replay, success: true, now: 2200)
        round.finish(token: replay, success: false, now: 2300)
        for invalid in [Double.nan, .infinity, 2199] {
            round.answer(.lower, now: invalid)
            #expect(round.phase == .waiting)
        }
        round.answer(original.direction, now: 2387.5)
        round.answer(.lower, now: 2600)
        #expect(round.phase == .answered)
        #expect(round.current == original)
        let feedback = try #require(round.feedback)
        #expect(feedback.correct)
        #expect(feedback.replayCount == 1)
        #expect(feedback.responseTimeMs == 187.5)
        #expect(feedback.signedCents == original.signedCents)
        #expect(round.answered == 1)
        #expect(!round.canPlay)
        round.next()
        round.next()
        #expect(round.index == 2)
        #expect(round.replayCount == 0)
        #expect(round.feedback == nil)
    }

    @Test(arguments: DirectionMode.allCases)
    func completedRound(mode: DirectionMode) throws {
        var round = try DirectionRound(mode: mode, level: 25) { 0.4 }
        let count = round.trialCount
        for i in 1...count {
            let time = Double(i * 2000)
            try completePlayback(&round, at: time)
            #expect(round.canPlay == (mode == .practice))
            if mode == .assessment {
                let replay = round.play()
                #expect(replay == nil)
            }
            #expect(round.feedback == nil)
            #expect(round.result == nil)
            round.answer(.higher, now: time + Double(i))
            #expect(round.phase == (i == count ? .completed : .answered))
            if mode == .practice {
                #expect(round.feedback?.correct == (round.current.secondHz > round.current.firstHz))
            } else {
                #expect(round.feedback == nil)
            }
            if i < count { #expect(round.result == nil) }
            round.next()
        }
        let result = try #require(round.result)
        #expect(round.retriedPairCount == (mode == .practice ? 0 : nil))
        #expect(result.correct == count / 2)
        #expect(result.answered == count)
        #expect(result.omissions == 0)
        #expect(result.accuracy == 0.5)
        #expect(result.meanMs == Double(count + 1) / 2)
        #expect(result.medianMs == Double(count + 1) / 2)
        round.interrupt()
        round.end()
        round.answer(.lower, now: 50000)
        #expect(round.phase == .completed)
        #expect(round.result == result)
        #expect(!round.canPlay)
    }

    @Test func completedPracticeCountsDistinctRetriedPairs() throws {
        var round = try DirectionRound(mode: .practice, level: 700) { 0.4 }
        for index in 1...round.trialCount {
            let time = Double(index * 5000)
            if index == 1 {
                try completePlayback(&round, at: time - 2400)
                try completePlayback(&round, at: time - 1200)
            } else if index == round.trialCount {
                let token = try startPlayback(&round)
                round.interrupt()
                round.finish(token: token, success: true, now: time - 1200)
            }
            try completePlayback(&round, at: time)
            #expect(round.retriedPairCount == nil)
            round.answer(.higher, now: time + 300)
            round.next()
        }
        #expect(round.retriedPairCount == 2)
        #expect(round.result?.correct == 5)
        #expect(round.result?.meanMs == 300)
    }

    @Test(arguments: DirectionMode.allCases, [true, false])
    func interruption(mode: DirectionMode, whilePlaying: Bool) throws {
        var round = try DirectionRound(mode: mode, level: 100)
        try completePlayback(&round, at: 1000)
        round.answer(round.current.direction, now: 1200)
        round.next()
        let pair = round.current
        let token = try startPlayback(&round)
        if !whilePlaying { round.finish(token: token, success: true, now: 2200) }
        round.interrupt()
        round.finish(token: token, success: true, now: 2400)
        round.answer(pair.direction, now: 2600)
        round.next()
        #expect(round.phase == .interrupted)
        #expect(round.answered == 1)
        #expect(round.retriedPairCount == nil)
        #expect(round.omissions == round.trialCount - 1)
        #expect(round.statistics?.accuracy == 1)
        #expect(round.statistics?.meanMs == 200)
        #expect(round.result == nil)
        #expect(round.feedback == nil)
        if mode == .practice {
            try completePlayback(&round, at: 3600)
            #expect(round.current == pair)
            round.answer(pair.direction, now: 3700)
            #expect(round.feedback?.responseTimeMs == 100)
            #expect(round.answered == 2)
        } else {
            let replay = round.play()
            #expect(replay == nil)
        }
        round.end()
        #expect(round.phase == .ended)
        #expect(round.result == nil)
        #expect(!round.canPlay)
    }

    @Test func retryReplacesAnInvalidAttemptWithoutAddingAMiss() throws {
        var practice = try DirectionRound(mode: .practice, level: 200) { 0.25 }
        #expect(practice.status == .incomplete)
        #expect(practice.attempted == 0 && practice.invalidPairs == 0)
        let first = try startPlayback(&practice)
        #expect(practice.attempted == 1 && practice.invalidPairs == 1)
        practice.finish(token: first, success: false, now: 1)
        #expect(practice.status == .incomplete)
        try completePlayback(&practice, at: 2)
        #expect(practice.validPairs == 1 && practice.invalidPairs == 0)
        #expect(practice.answered == 0 && practice.omissions == 10)
        practice.answer(.lower, now: 3)
        practice.end()
        #expect(practice.status == .abandoned)
        #expect(practice.answered == 1 && practice.invalidPairs == 0 && practice.omissions == 9)
        #expect(practice.result == nil && practice.completedPracticeTrials == nil)
    }

    @Test func invalidAndAbandonedAssessmentsConcealAnswersAndKeepTheirFirstReason() throws {
        for reason in ["audio", "stop", "foreground", "exit", "cancel"] {
            var round = try DirectionRound(mode: .assessment, level: 200) { 0.25 }
            try completePlayback(&round, at: 10)
            round.answer(.higher, now: 20)
            round.next()
            let request = try startPlayback(&round)
            switch reason {
            case "audio": round.finish(token: request, success: false, now: 40)
            case "stop": round.interrupt()
            case "foreground": round.interrupt(leavingForeground: true)
            case "exit":
                round.finish(token: request, success: true, now: 40)
                round.end()
            default: round.end(cancellingPlayback: true)
            }
            round.finish(token: request, success: true, now: 50)
            round.end()
            let abandoned = reason == "foreground" || reason == "exit"
            #expect(round.status == (abandoned ? .abandoned : .invalid))
            #expect(round.attempted == 2 && round.answered == 1)
            #expect(round.validPairs == 1 && round.invalidPairs == 1)
            #expect(round.omissions == 19 && round.result == nil && round.feedback == nil)
        }
    }

    @Test func incompleteRoundCountsOnlyValidAnswers() throws {
        var round = try DirectionRound(mode: .assessment, level: 200) { 0.5 }
        for (i, elapsed) in [900.0, 100, 200].enumerated() {
            let time = Double(i * 2000)
            try completePlayback(&round, at: time)
            let correct = round.current.direction
            let wrong: DirectionAnswer = correct == .higher ? .lower : .higher
            round.answer(i == 1 ? wrong : correct, now: time + elapsed)
            round.next()
        }
        let failed = try startPlayback(&round)
        round.finish(token: failed, success: false, now: 7000)
        round.answer(.higher, now: 7200)
        round.end()
        let partial = try #require(round.statistics)
        #expect(partial.answered == 3)
        #expect(partial.correct == 2)
        #expect(partial.omissions == 17)
        #expect(partial.accuracy == 2.0 / 3)
        #expect(partial.meanMs == 400)
        #expect(partial.medianMs == 200)
        #expect(round.result == nil)
        #expect(round.feedback == nil)
    }

    @Test func failedPlaybackAndSupersededRound() throws {
        var round = try DirectionRound(mode: .practice, level: 700)
        let original = round.current
        let token = try startPlayback(&round)
        round.finish(token: token, success: false, now: 1)
        #expect(round.phase == .interrupted)
        #expect(round.statistics == nil)
        let retry = try startPlayback(&round)
        #expect(round.current == original)
        round.end()
        round.finish(token: retry, success: true, now: 2)
        #expect(round.phase == .ended)
        #expect(round.answered == 0)

        round = try DirectionRound(mode: .assessment, level: 700)
        let fresh = try startPlayback(&round)
        round.finish(token: retry, success: true, now: 3)
        #expect(round.phase == .playing)
        round.finish(token: fresh, success: true, now: .nan)
        #expect(round.phase == .interrupted)
        #expect(!round.canPlay)
        #expect(round.result == nil)
    }
}
