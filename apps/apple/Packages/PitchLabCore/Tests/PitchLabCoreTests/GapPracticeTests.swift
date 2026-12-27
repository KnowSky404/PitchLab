import Testing
@testable import PitchLabCore

struct GapPracticeTests {
    @Test func allDistanceStartsAndBothOrders() throws {
        #expect(PitchDistance.protocolID == "relative-distance" && PitchDistance.version == 1)
        for side in WiderPair.allCases {
            for a in [60, 63, 67, 70] {
                for b in [60, 63, 67, 70] {
                    let prompt = try PitchDistance.prompt(a, b, wider: side)
                    #expect(prompt.target == side && prompt.pairs.count == 2)
                    for (i, pair) in prompt.pairs.enumerated() {
                        let start = try Pitch.nearest(pair.firstHz).note.midi
                        let end = try Pitch.nearest(pair.secondHz).note.midi
                        #expect(start == (i == 0 ? a : b))
                        #expect([60, 63, 67, 70].contains(end))
                        let expected = i == side.rawValue ? 700 : 300
                        let cents = try Pitch.absoluteCents(actual: pair.secondHz, target: pair.firstHz)
                        #expect(abs(cents - Double(expected)) < 1e-9)
                        #expect((i == 0 ? side.firstCents : side.secondCents) == expected)
                    }
                }
            }
        }
        #expect(throws: ListeningError.note) { try PitchDistance.prompt(64, 60, wider: .first) }
        #expect(throws: ListeningError.note) { try PitchDistance.prompt(63, 71, wider: .second) }
    }

    @Test func allAscendingIntervalsAndStarts() throws {
        #expect(IntervalPractice.protocolID == "interval-identification" && IntervalPractice.version == 1)
        for start in 48...71 {
            for step in [3, 5, 7] {
                let target = try #require(RisingInterval(rawValue: step))
                let prompt = try IntervalPractice.prompt(start, interval: target)
                let pair = try #require(prompt.pairs.first)
                #expect(prompt.pairs.count == 1 && prompt.target == target)
                let a = try Note(midi: start), b = try Note(midi: start + step)
                #expect(pair.firstHz == a.frequency && pair.secondHz == b.frequency)
                let signed = try Pitch.cents(actual: pair.secondHz, target: pair.firstHz)
                #expect(abs(signed - Double(step * 100)) < 1e-9)
            }
        }
        for start in [47, 72, Int.min, Int.max] {
            #expect(throws: ListeningError.note) { try IntervalPractice.prompt(start, interval: .perfectFourth) }
        }
    }

    @Test func webDrawOrderReplayAndVisibility() throws {
        // Original Web start(), seed 10, uint32 LCG. Includes descending and repeated pairs.
        var x: UInt32 = 10
        func draw() -> UInt32 {
            x = x &* 1664525 &+ 1013904223
            return x
        }
        try exercise(PitchDistance(draw: draw), [
            [63,70,60,63], [63,70,60,63], [70,67,67,60], [63,60,60,67],
            [70,67,67,60], [70,63,67,70], [63,60,60,67], [70,63,67,70]
        ]) { abs($0[1] - $0[0]) == 7 ? .first : .second }
        x = 10
        try exercise(IntervalPractice(draw: draw), [
            [57,60], [61,68], [71,78], [48,55], [59,62], [66,73], [54,57], [68,71]
        ]) { try #require(RisingInterval(rawValue: $0[1] - $0[0])) }
        x = 10
        try exercise(IntervalPractice(options: .three, draw: draw), [
            [57,60], [65,72], [54,61], [61,66], [66,71], [60,67],
            [71,76], [68,71], [67,74], [54,57], [59,62], [48,53]
        ]) { try #require(RisingInterval(rawValue: $0[1] - $0[0])) }
    }

    private func exercise<C>(_ initial: GapPractice<C>, _ midi: [[Int]], truth: ([Int]) throws -> C) throws {
        var r = initial
        #expect(r.count == midi.count)
        let answer = try #require(r.choices.first)
        var targets: [C] = []
        for (i, notes) in midi.enumerated() {
            let original = r.playingPairs
            let expected = try notes.map { try Note(midi: $0).frequency }
            #expect(original.flatMap { [$0.firstHz, $0.secondHz] } == expected)
            #expect(r.index == i && r.remaining == r.count - i)
            for n in 0...2 {
                #expect(r.phase == .playing && r.feedback == nil && r.replays == n)
                #expect(r.playingPairs == original)
                #expect(throws: ListeningError.transition) { try r.answer(answer) }
                #expect(throws: ListeningError.transition) { try r.more() }
                try r.ended()
                #expect(r.playingPairs.isEmpty && r.phase == .ready && r.feedback == nil)
                #expect(throws: ListeningError.transition) { try r.ended() }
                if n < 2 { try r.more() }
            }
            #expect(throws: ListeningError.transition) { try r.more() }
            try r.answer(answer)
            #expect(throws: ListeningError.transition) { try r.answer(answer) }
            let result = try #require(r.feedback)
            let expectedChoice = try truth(notes)
            targets.append(result.target)
            #expect(result.target == expectedChoice && result.choice == answer)
            #expect(result.correct == (expectedChoice == answer))
            #expect(r.remaining == r.count - i - 1)
            if i + 1 < midi.count { try r.more() }
        }
        for choice in r.choices { #expect(targets.filter { $0 == choice }.count == 4) }
        #expect(r.phase == .done && r.remaining == 0)
        #expect(throws: ListeningError.transition) { try r.more() }
    }

    @Test func rejectedDrawsAndWrongSet() throws {
        var calls = 0
        #expect(throws: ListeningError.randomness) {
            try IntervalPractice { calls += 1; return .max }
        }
        #expect(calls == 32)
        calls = 0
        let last = try sampleIndex(24) { calls += 1; return calls == 32 ? 23 : .max }
        #expect(last == 23 && calls == 32)
        #expect(throws: ListeningError.randomness) { try PitchDistance { .max } }
        var r = try IntervalPractice { 0 }
        try r.ended()
        #expect(throws: ListeningError.transition) { try r.answer(.perfectFourth) }
        #expect(r.phase == .ready && r.feedback == nil && r.remaining == 8)
    }
}
