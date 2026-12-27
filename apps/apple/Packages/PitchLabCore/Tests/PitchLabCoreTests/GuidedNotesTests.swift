import Testing
import PitchLabCore

struct GuidedNotesTests {
    @Test func webShuffleReplayAndDisclosure() throws {
        // Real Web start() and results(), LCG seed 73, modulus 2^32.
        let fixtures: [(GuidedNotes.Choices, GuidedNotes.Mode, [Int])] = [
            (.two, .practice, [64,64,67,64,67,67,64,67]),
            (.two, .assessment, [67,64,64,67,64,67,64,67,67,67,64,67,67,64,64,64]),
            (.three, .practice, [62,65,69,69,65,62,62,69,65,69,65,62]),
            (.three, .assessment, [62,69,62,62,62,62,65,65,65,69,69,62,65,65,62,69,69,65,65,69,69,69,62,65])
        ]
        for (set, mode, targets) in fixtures {
            var seed: UInt32 = 73
            var round = try GuidedNotes(choices: set, mode: mode) {
                seed = seed &* 1664525 &+ 1013904223
                return seed
            }
            let first = set.notes[0]
            #expect(round.count == targets.count)
            for (i, target) in targets.enumerated() {
                let pair = try #require(round.playingPair)
                let note = try set.preview(target)
                #expect(abs(pair.firstHz - 261.6255653005986) < 1e-10 && pair.secondHz == note.frequency)
                #expect(round.feedback == nil && round.report == nil && round.replays == 0)
                #expect(throws: ListeningError.transition) { try round.answer(first) }
                try round.ended()
                #expect(throws: ListeningError.transition) { try round.ended() }
                #expect(throws: ListeningError.transition) { try round.answer(60) }
                if mode == .practice {
                    for replay in 1...2 {
                        try round.more()
                        #expect(round.playingPair == pair && round.replays == replay)
                        try round.ended()
                    }
                }
                #expect(throws: ListeningError.transition) { try round.more() }
                try round.answer(first)
                #expect(throws: ListeningError.transition) { try round.answer(first) }
                if i + 1 < targets.count {
                    #expect(round.report == nil)
                    #expect((round.feedback != nil) == (mode == .practice))
                    try round.more()
                }
            }
            #expect(throws: ListeningError.transition) { try round.more() }
            let result = try #require(round.report)
            #expect(result.trials.map(\.target) == targets)
            #expect(result.correct == mode.repetitions)
            for row in result.rows {
                #expect(row.total == mode.repetitions)
                #expect(row.errors == (row.target == first ? 0 : mode.repetitions))
                #expect(row.mistakes.count == set.notes.count - 1)
                for (wrong, count) in row.mistakes {
                    #expect(count == (wrong == first ? mode.repetitions : 0))
                }
            }
        }
    }

    @Test func boundedRejectionAndPreview() throws {
        var calls = 0
        #expect(throws: ListeningError.randomness) {
            _ = try GuidedNotes(choices: .three, mode: .practice) { calls += 1; return .max }
        }
        #expect(calls == 32)
        for set in GuidedNotes.Choices.allCases {
            for note in 59...70 {
                if note == 60 || set.notes.contains(note) {
                    let preview = try set.preview(note)
                    #expect(preview.midi == note)
                } else {
                    #expect(throws: ListeningError.note) { _ = try set.preview(note) }
                }
            }
        }
    }
}
