import Testing
@testable import PitchLabCore

struct RhythmPracticeTests {
    typealias Run = RhythmPractice

    @Test func gridsAndFeedbackMatchTheWebDeck() throws {
        #expect(Run.bpm == 90 && Run.version == 1 && Run.count == 8)
        #expect(Run.Kind.beat.protocolID == "beat" && Run.Kind.patterns.protocolID == "rhythm-patterns")
        for kind in Run.Kind.allCases {
            var n: UInt32 = 8
            var run = try Run(kind: kind) { n -= 1; return n } // no swaps
            #expect(n == 1)
            for i in 0..<8 {
                let original = try #require(run.playingPrompt)
                let target = kind.choices[i / 4]
                let wrong: Run.Choice = kind == .beat ? .same : .early
                let answer = kind.choices[i % 2]
                let beats: [Double]
                let detail: Run.Explanation
                switch kind {
                case .beat:
                    beats = [0, 1, 2, 3, i < 4 ? 3.75 : 4.25]
                    detail = .beat(early: i < 4)
                    #expect(original.finishMs == 10_000.0 / 3)
                case .patterns:
                    let a = i % 2 == 0, b = i < 4 ? a : !a
                    beats = [0, 1, a ? 2 : 2.5, 3, 5, 6, b ? 7 : 7.5, 8]
                    detail = .patterns(a ? .steady : .delayed, b ? .steady : .delayed)
                    #expect(original.finishMs == 6000)
                }
                let grid = beats.map { $0 * 60_000 / 90 }
                #expect(original.onsetsMs == grid)
                #expect(run.index == i && run.remaining == 8 - i)
                for play in 0...2 {
                    #expect(run.playingPrompt == original && run.feedback == nil && run.replays == play)
                    #expect(throws: ListeningError.transition) { try run.answer(answer) }
                    #expect(throws: ListeningError.transition) { try run.more() }
                    try run.ended()
                    #expect(throws: ListeningError.transition) { try run.ended() }
                    #expect(throws: ListeningError.transition) { try run.answer(wrong) }
                    #expect(run.playingPrompt == nil && run.phase == .ready && run.feedback == nil)
                    if play < 2 { try run.more() }
                }
                #expect(throws: ListeningError.transition) { try run.more() }
                try run.answer(answer)
                let feedback = try #require(run.feedback)
                #expect(feedback.explanation == detail && feedback.explanation.target == target)
                #expect(feedback.correct == (answer == target) && feedback.choice == answer)
                #expect(throws: ListeningError.transition) { try run.answer(answer) }
                #expect(run.remaining == 7 - i)
                if i < 7 { try run.more() }
            }
            #expect(run.phase == .done && run.remaining == 0)
            #expect(throws: ListeningError.transition) { try run.more() }
        }
    }

    @Test func malformedOrMissingPulsesAndRejectionLimit() throws {
        for kind in Run.Kind.allCases {
            let grid = try #require(Run(kind: kind) { 0 }.playingPrompt).onsetsMs
            #expect(throws: ListeningError.note) { try Run.Prompt(kind: kind, onsetsMs: Array(grid.dropLast())) }
            for i in grid.indices {
                for delta in [0.001, .nan, .infinity] {
                    var invalid = grid
                    invalid[i] += delta
                    #expect(throws: ListeningError.note) { try Run.Prompt(kind: kind, onsetsMs: invalid) }
                }
            }
            var calls = 0
            #expect(throws: ListeningError.randomness) { try Run(kind: kind) { calls += 1; return .max } }
            #expect(calls == 33) // eight accepts any word, seven rejects the next 32
        }
    }

    @Test func everyIndexedShufflePath() throws {
        for kind in Run.Kind.allCases {
            var histogram: [Int: Int] = [:]
            for path in 0..<40_320 {
                var code = path, range = 8, key = 0
                var run = try Run(kind: kind) {
                    let j = code % range
                    code /= range
                    range -= 1
                    return UInt32(j)
                }
                for i in 0..<8 {
                    try run.ended()
                    try run.answer(kind.choices[0])
                    guard let feedback = run.feedback else { throw ListeningError.transition }
                    key *= 4
                    switch feedback.explanation {
                    case .beat(let early): key += early ? 0 : 1
                    case .patterns(let a, let b): key += (a == .steady ? 0 : 2) + (b == .steady ? 0 : 1)
                    }
                    if i < 7 { try run.more() }
                }
                histogram[key, default: 0] += 1
            }
            let count = kind == .beat ? 70 : 2520
            #expect(histogram.count == count)
            #expect(histogram.values.allSatisfy { $0 == 40_320 / count })
        }
    }
}
