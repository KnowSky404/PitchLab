import Foundation
import Testing
@testable import PitchLabCore

struct VocalRoundTests {
    private enum Failure: Error { case transition }
    private func open(_ id: UUID, round: inout VocalRound) throws {
        #expect(round.guardElapsed(id) == nil)
        #expect(round.playbackEnded(id, naturally: true) == .wait(id, milliseconds: 350))
        #expect(round.guardElapsed(id) == .listen(id))
        #expect(round.guardElapsed(id) == nil)
    }

    @Test(arguments: VocalControl.Motion.allCases)
    func noReferenceAndDeadline(_ motion: VocalControl.Motion) throws {
        var round = VocalRound(.control(motion))
        guard case let .listen(id)? = try round.start(draw: { .nan }) else { throw Failure.transition }
        #expect(round.displayLive)
        #expect(!round.canReplay)
        for ms in stride(from: 64, to: 5_000, by: 40) {
            let t = Double(ms) / 5_000
            let cents: Double = switch motion {
            case .steady: 0
            case .up: t * 300
            case .down: -t * 300
            case .arch: 300 * sin(.pi * t)
            case .dip: -300 * sin(.pi * t)
            }
            let hz = try Pitch.transpose(220, byCents: cents)
            let pending = try round.receive(id, elapsedMs: Double(ms), hz: hz, draw: { .nan })
            #expect(pending == nil)
            #expect(round.completed == nil)
        }
        let end = try round.receive(id, elapsedMs: 5_024, hz: .nan, draw: { .nan })
        #expect(end == .close)
        guard case let .control(result)? = round.completed?.first else { throw Failure.transition }
        #expect(result.outcome == .success)
        #expect(result.frames == 124)
        #expect(result.validMs == 4_936)
    }

    @Test func guidedReplayDiscardsOldFramesAndReusesExactlyOneTarget() throws {
        let source = VocalRound.Targets.list([220, 330], low: 220, high: 330)
        var round = VocalRound(.matching(source, .ten, .oneSecond, .guided))
        guard case let .play(id, hz)? = try round.start(draw: { 0.5 }) else { throw Failure.transition }
        #expect(hz == 330)
        try open(id, round: &round)
        #expect(round.displayedTarget == hz)
        _ = try round.receive(id, elapsedMs: 100, hz: 220, draw: { .nan })
        guard case let .play(replacement, sameHz)? = round.replay() else { throw Failure.transition }
        #expect(replacement != id && sameHz == hz)
        try open(replacement, round: &round)
        #expect(round.replay() == nil)
        _ = try round.receive(id, elapsedMs: 5_024, hz: nil, draw: { .nan })
        #expect(round.completed == nil)
        _ = try round.receive(replacement, elapsedMs: 5_000, hz: hz, draw: { .nan })
        guard case let .matching(target, replay, metrics)? = round.completed?.first else { throw Failure.transition }
        #expect(replay && target == hz)
        #expect(metrics.frames == 0 && metrics.outcome == .unmeasurable)
    }

    @Test func threeConcealedDrawsAndNoIntermediateResults() throws {
        var round = VocalRound(.matching(.region(low: 110, high: 440), .oneHundred, .oneSecond, .unassisted))
        var action = try round.start(draw: { 0.5 })
        for _ in 0..<3 {
            guard case let .play(id, hz)? = action else { throw Failure.transition }
            #expect(hz == 220)
            try open(id, round: &round)
            #expect(!round.displayLive)
            #expect(round.displayedTarget == nil && round.completed == nil)
            #expect(round.replay() == nil)
            action = try round.receive(id, elapsedMs: 5_000, hz: nil, draw: { 0.5 })
        }
        #expect(action == .close)
        #expect(round.completed?.count == 3)
    }

    @Test func delayedAndInterrupted() throws {
        var round = VocalRound(.matching(.anchor(220), .fifty, .twoSeconds, .delayed))
        guard case let .play(id, _)? = try round.start(draw: { .nan }) else { throw Failure.transition }
        #expect(round.trialCount == 1)
        try open(id, round: &round)
        #expect(!round.displayLive && !round.canReplay)
        #expect(round.cancel() == .close)
        let stale = try round.receive(id, elapsedMs: 5_000, hz: nil, draw: { .nan })
        #expect(stale == nil && round.completed == nil)
        var other = VocalRound(.matching(.fixed(440), .ten, .halfSecond, .guided))
        guard case let .play(second, _)? = try other.start(draw: { .nan }) else { throw Failure.transition }
        #expect(other.playbackEnded(second, naturally: false) == .close)
        #expect(other.guardElapsed(second) == nil)
        #expect(other.completed == nil)
    }

    @Test(arguments: [false, true])
    func onlyScoredObservationsAreAvailableOnce(_ consent: Bool) throws {
        var round = VocalRound(.matching(.fixed(440), .ten, .oneSecond, .guided),
                               retainDerivedTraces: consent)
        guard case let .play(old, _)? = try round.start(draw: { .nan }) else { throw Failure.transition }
        try open(old, round: &round)
        _ = try round.receive(old, elapsedMs: 60, hz: 330, draw: { .nan })
        guard case let .play(id, _)? = round.replay() else { throw Failure.transition }
        try open(id, round: &round)
        _ = try round.receive(id, elapsedMs: 63.6, hz: nil, draw: { .nan })
        _ = try round.receive(id, elapsedMs: 104, hz: 440, draw: { .nan })
        _ = try round.receive(id, elapsedMs: 5_000, hz: 880, draw: { .nan })
        let result = round.takeCompletedTraces()
        if consent {
            #expect(result?.count == 1)
            let points = try #require(result?.first)
            #expect(points.map(\.elapsedMs) == [64, 104])
            #expect(points.map(\.frequencyHz) == [nil, 440])
        } else {
            #expect(result == nil)
        }
        let second = round.takeCompletedTraces()
        #expect(second == nil)
        #expect(round.completed?.count == 1)
    }

    @Test(arguments: [1, 2, 3, 4])
    func concealedTracesRequireCompleteUninterruptedAssessment(_ stopAfter: Int) throws {
        var round = VocalRound(.matching(.fixed(220), .fifty, .oneSecond, .unassisted),
                               retainDerivedTraces: true)
        var effect = try round.start(draw: { .nan })
        for trial in 1...3 {
            guard case let .play(id, _)? = effect else { throw Failure.transition }
            try open(id, round: &round)
            _ = try round.receive(id, elapsedMs: 80, hz: Double(220 + trial), draw: { .nan })
            let premature = round.takeCompletedTraces()
            #expect(premature == nil)
            effect = try round.receive(id, elapsedMs: 5_000, hz: nil, draw: { .nan })
            if trial == stopAfter {
                round.cancel()
                let revoked = round.takeCompletedTraces()
                #expect(revoked == nil)
                return
            }
        }
        let traces = round.takeCompletedTraces()
        #expect(traces?.map { $0.first?.frequencyHz } == [221, 222, 223])
    }

    @Test func rejectMalformedSourcesAndDraws() {
        for source in [VocalRound.Targets.fixed(.infinity), .anchor(64), .region(low: 400, high: 100),
                       .list([], low: 65, high: 1000), .list([400], low: 100, high: 300),
                       .list(Array(repeating: 220, count: 33), low: 65, high: 1000)] {
            #expect(throws: VocalRound.Invalid.target) { try source.draw { 0 } }
        }
        for x in [Double.nan, -0.1, 1.0] {
            #expect(throws: VocalRound.Invalid.draw) { try VocalRound.Targets.region(low: 110, high: 440).draw { x } }
        }
    }
}
