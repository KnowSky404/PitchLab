import Testing
import Foundation
@testable import PitchLabCore

struct AdaptivePracticeTests {
    @Test func allWebPathsAndLimitPrecedence() throws {
        var terminal = 0, collision = 0
        func visit(_ state: AdaptivePractice.Position) throws {
            if let stop = state.stop {
                terminal += 1
                if state.count == 16 && state.blocks == 3 { collision += 1 }
                guard state.count <= 16, state.blocks <= 3,
                      stop == (state.blocks == 3 ? .boundary : .limit),
                      state.blocks == 3 || state.count == 16,
                      state.suggestion == (state.blocks == 3 ? nil : state.gap)
                else { throw ListeningError.transition }
                return
            }
            guard state.suggestion == nil, state.count < 16 else { throw ListeningError.transition }
            for hit in [true, false] {
                var next = state
                try next.advance(hit: hit)
                try visit(next)
            }
        }
        try visit(.init())
        #expect(terminal == 26449)
        #expect(collision == 2535)
    }

    @Test func startingStreakAndCumulativeEdges() throws {
        var run = AdaptivePractice { 0 }
        #expect(run.position.gap == 100)
        #expect(throws: ListeningError.transition) { try run.answer(.higher) }
        for (i, answer) in "NNNYYNNYYNN".enumerated() {
            try run.ended()
            #expect(throws: ListeningError.transition) { try run.next() }
            try run.answer(answer == "Y" ? .higher : .lower)
            let feedback = try #require(run.feedback)
            #expect(feedback.blocked == [2, 6, 10].contains(i))
            #expect(feedback.gap == [100, 200, 400, 400, 400, 200, 400, 400, 400, 200, 400][i])
            #expect(run.position.streak == [3, 7].contains(i))
            #expect(throws: ListeningError.transition) { try run.answer(.lower) }
            if i < 10 { try run.next { 0 }; #expect(run.feedback == nil) }
        }
        #expect(run.phase == .done && run.position.stop == .boundary)
        #expect(run.position.suggestion == nil)
        #expect(throws: ListeningError.transition) { try run.next() }
    }

    @Test func endpointsAndTruth() throws {
        for sign: UInt32 in [0, 0x7fff_ffff, 0x8000_0000, .max] {
            for location: UInt32 in [0, .max] {
                for hit in [true, false] {
                    var calls = 0
                    func draw() -> UInt32 {
                        calls += 1
                        return calls % 2 == 1 ? sign : location
                    }
                    var run = AdaptivePractice(draw: draw)
                    while true {
                        let first = run.pair.firstHz, second = run.pair.secondHz
                        let gap = try Pitch.cents(actual: second, target: first)
                        #expect(abs(abs(gap) - Double(run.position.gap)) < 1e-9)
                        #expect((gap > 0) == (sign < 0x8000_0000))
                        #expect(min(first, second) >= 110 && max(first, second) <= 880)
                        if location == 0 { #expect(min(first, second) == 110) }
                        else { #expect(max(first, second) > 879.999999) }
                        try run.ended()
                        try run.answer((gap > 0) == hit ? .higher : .lower)
                        #expect(run.feedback?.hit == hit)
                        if run.phase == .done { break }
                        try run.next(draw: draw)
                    }
                    #expect(run.position.count == (hit ? 12 : 5))
                    #expect(calls == 2 * run.position.count)
                }
            }
        }
    }
}
