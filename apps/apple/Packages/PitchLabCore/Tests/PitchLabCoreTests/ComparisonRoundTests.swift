import Foundation
import Testing
@testable import PitchLabCore

struct ComparisonRoundTests {
    typealias Round = ComparisonRound

    private func seeded(_ seed: UInt32) -> () -> UInt32 {
        var state = seed
        return {
            state = state &* 1664525 &+ 1013904223
            return state
        }
    }

    @Test func webVector() throws {
        // comparison.ts, start(100, "practice", 35, seeded(42)), zero-based second-choice indices below.
        var round = try Round(exercise: .pitch(.one), mode: .practice, volume: 35, draw: seeded(42))
        #expect(round.exercise.protocolID == "pitch-direction-roving" && round.exercise.protocolVersion == 1)
        let first = [194.10585241343446, 249.0632963560708, 271.7111822785948, 643.5832738452209,
                     821.6478262604265, 139.76584693472543, 374.39824837004295, 302.07231795045493,
                     122.74718276620987, 182.76039505745695, 617.3169769670553, 139.26842818459204]
        for i in first.indices {
            if i > 0 { try round.more() }
            let pair = try #require(round.playingPair)
            #expect(abs(pair.firstHz - first[i]) < 1e-11)
            try round.ended(at: Double(i * 2000))
            try round.answer([0, 2, 3, 4, 6, 9, 11].contains(i) ? .second : .first, at: Double(i * 2000 + 200))
            #expect(round.feedback?.ms == 200)
        }
        let report = try #require(round.report)
        #expect(report.map(\.correct) == [7, 3, 4, 4, 2, 2, 3, 1, 2, 2, 1, 1, 2, 1, 1])
        #expect(report.map(\.count) == [12, 6, 6, 8, 4, 4, 4, 2, 2, 4, 2, 2, 4, 2, 2])
        #expect(abs(report[0].low - 0.3195073356553728) < 1e-14)
        #expect(abs(report[0].high - 0.8067425380947535) < 1e-14)
    }

    @Test(arguments: [Round.Mode.practice, .assessment])
    func independentGainCells(_ mode: Round.Mode) throws {
        let n = mode == .practice ? 12 : 24
        for difference in Round.Difference.allCases {
            for seed in [0, 42, UInt32(difference.rawValue)] {
                let exercise = Round.Exercise.pitch(difference)
                let round = try Round(exercise: exercise, mode: mode, volume: 100, draw: seeded(seed))
                #expect(round.count == n)
                for key in Round.Choice.allCases {
                    let sign = round.pairs.filter { $0.key(for: exercise) == key }
                    #expect(sign.count == n / 2)
                    for order in Round.Order.allCases {
                        #expect(sign.filter { $0.order == order }.count == n / 6)
                    }
                    for peak in [0.08, 0.16] {
                        #expect(sign.filter { $0.firstPeak == peak }.count == n / 4)
                        #expect(sign.filter { $0.secondPeak == peak }.count == n / 4)
                        #expect(sign.filter { $0.firstPeak == peak && $0.secondPeak == peak }.count == n / 12)
                    }
                }
                for pair in round.pairs {
                    let cents = 1200 * log2(pair.secondHz / pair.firstHz)
                    #expect(abs(abs(cents) - Double(difference.rawValue)) < 1e-9)
                    #expect((pair.key(for: exercise) == .first) == (cents > 0))
                }
            }
            var draw = 0
            let endpoints = try Round(exercise: .pitch(difference), mode: mode, volume: 1) {
                defer { draw += 1 }
                return draw < n && draw % 2 == 1 ? .max : 0
            }
            let hz = endpoints.pairs.flatMap { [$0.firstHz, $0.secondHz] }
            #expect(hz.min() == 110)
            let highest = try #require(hz.max())
            #expect(highest <= 880 && highest > 879.99999)
        }
    }

    @Test func assessmentWithholdsAnswersAndReplay() throws {
        var round = try Round(exercise: .gain, mode: .assessment, volume: 1, draw: seeded(23))
        #expect(round.exercise.protocolID == "digital-gain-order")
        #expect(round.count == 24)
        for i in 0..<24 {
            if i > 0 { try round.more() }
            #expect(round.completed == nil && round.report == nil)
            let pair = try #require(round.playingPair)
            #expect(pair.firstHz == 440 && pair.secondHz == 440)
            #expect([pair.firstPeak, pair.secondPeak].sorted() == [0.08, 0.16])
            try round.ended(at: Double(i))
            #expect(throws: Round.Invalid.self) { try round.more() }
            try round.answer(pair.firstPeak > pair.secondPeak ? .first : .second, at: Double(i))
            #expect(round.feedback == nil && round.playingPair == nil)
            #expect(throws: Round.Invalid.self) { try round.answer(.first, at: Double(i)) }
        }
        let report = try #require(round.report)
        #expect(report.map(\.correct) == [24, 12, 12])
        #expect(report[0].high == 1)
        #expect(round.completed?.count == 24)
        #expect(throws: Round.Invalid.self) { try round.more() }
    }

    @Test func exactReplayAndClock() throws {
        var round = try Round(exercise: .pitch(.quarter), mode: .practice, volume: 35, draw: seeded(42))
        let original = round.playingPair
        #expect(throws: Round.Invalid.self) { try round.ended(at: .infinity) }
        for i in 0..<32 {
            #expect(round.playingPair == original)
            #expect(throws: Round.Invalid.self) { try round.answer(.first, at: 10) }
            try round.ended(at: Double(i * 2000))
            #expect(throws: Round.Invalid.self) { try round.ended(at: .nan) }
            try round.more()
        }
        #expect(throws: Round.Invalid.self) { try round.ended(at: 0) }
        try round.ended(at: 64000)
        #expect(throws: Round.Invalid.self) { try round.more() }
        for invalid in [Double.nan, .infinity, 63999] {
            #expect(throws: Round.Invalid.self) { try round.answer(.second, at: invalid) }
        }
        try round.answer(.second, at: 64123)
        #expect(round.feedback?.ms == 123 && round.feedback?.replays == 32)
        #expect(round.feedback?.pair == original && round.report == nil)
        try round.more()
        #expect(round.replays == 0 && round.feedback == nil)
    }

    @Test func rejectsModuloTailAndUnsupportedSetup() throws {
        for volume in [0, 101] {
            #expect(throws: Round.Invalid.self) { try Round(exercise: .gain, mode: .practice, volume: volume) }
        }
        var count = 0
        #expect(throws: Round.Invalid.self) {
            try Round(exercise: .gain, mode: .practice, volume: 100) { count += 1; return .max }
        }
        #expect(count == 32)
        count = 0
        let retried = try Round(exercise: .gain, mode: .practice, volume: 100) {
            count += 1
            return count == 1 ? .max : 0
        }
        #expect(count == 12)
        let zero = try Round(exercise: .gain, mode: .practice, volume: 100) { 0 }
        #expect(retried.pairs == zero.pairs)
        #expect(Round.Difference.allCases.map(\.rawValue) == [10, 25, 50, 100, 200, 400])
        #expect(Round.Example.fifth.pair.firstHz == 220 && Round.Example.octave.pair.secondHz == 440)
        #expect(Round.Example.fifth.pair.firstPeak == 0.12 && Round.Example.octave.pair.secondPeak == 0.12)
        #expect(Round.Example.gain.pair.firstPeak == 0.08 && Round.Example.gain.pair.secondPeak == 0.16)
    }
}
