import AVFoundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor @Suite(.serialized)
struct ListeningSessionTests {
    typealias Guided = ListeningSession<GuidedNotes>
    private var start: Guided.Action {
        .start { try GuidedNotes(choices: .two, mode: .practice) { 0 } }
    }

    private func wait(_ condition: @MainActor () async -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(4)
        while ContinuousClock.now < end {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        Issue.record("Timed out waiting for a listening transition")
        throw ListeningError.transition
    }

    @Test func scheduleMatchesWebEvents() throws {
        let first = 261.6255653005986
        for second: Double? in [nil, 440] {
            let plan = try ToneSchedule.listening(first: first, second: second, volume: 35)
            var events: [ToneSchedule.Event] = [
                .init(onsetMs: 0, durationMs: 400, attackMs: 12, releaseMs: 25, frequencyHz: first, peakGain: 0.12)
            ]
            if let second {
                events.append(.init(onsetMs: 600, durationMs: 400, attackMs: 12, releaseMs: 25,
                                    frequencyHz: second, peakGain: 0.12))
            }
            let expected = try ToneSchedule(events, volume: 35).waveData()
            let data = try plan.waveData()
            #expect(data == expected && plan.frameCount == (second == nil ? 19_200 : 48_000))
        }
    }

    @Test func stalePreviewAndBlockControls() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: .init())
        let s = Guided()
        defer { s.leave() }
        s.update(player: player, active: true, volume: 0.35)
        let setup = s.revision
        s.send(.preview { try GuidedNotes.Choices.two.preview(60) }, from: setup)
        s.send(start, from: setup)
        s.send(start, from: s.revision)
        try await wait { await output.starts == 1 }
        #expect(s.run == nil && s.preview?.midi == 60)
        let playing = s.revision
        s.send(.stop, from: playing)
        s.send(start, from: s.revision)
        await output.finish(0)
        try await wait { await output.starts == 2 }
        s.send(.stop, from: playing)
        let ticket = s.revision
        s.send(.answer(64), from: ticket)
        #expect(s.run?.phase == .playing && s.run?.answered == 0)
        await output.finish(1)
        try await wait { s.run?.phase == .ready }
        s.send(.answer(67), from: ticket)
        let ready = s.revision
        s.send(.more, from: ready)
        s.send(.more, from: ready)
        try await wait { await output.starts == 3 }
        #expect(s.run?.replays == 1)
        await output.finish(2)
        try await wait { s.run?.phase == .ready }
        s.send(.answer(67), from: ready)
        #expect(s.run?.answered == 0)
        let answer = s.revision
        s.send(.answer(64), from: answer)
        s.send(.answer(67), from: answer)
        #expect(s.run?.phase == .next && s.run?.answered == 1)
        s.update(player: player, active: true, volume: 0.36)
        #expect(s.missing == 7 && s.stopped && s.run == nil)
        s.send(start, from: s.revision)
        try await wait { await output.starts == 4 }
        s.leave()
        await output.finish(3)
        s.send(start, from: s.revision)
        #expect(s.run == nil && s.percent == nil)
    }

    @Test func interruptionBetweenPairsAndAfterAudio() async throws {
        let output = ControlledOutput(), center = NotificationCenter()
        let player = TonePlayer(output: output, center: center)
        let s = Guided()
        defer { s.leave() }
        s.update(player: player, active: true, volume: 0.35)
        for (i, name) in [AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
                          AVAudioSession.mediaServicesWereLostNotification,
                          AVAudioSession.mediaServicesWereResetNotification].enumerated() {
            s.send(start, from: s.revision)
            try await wait { await output.starts == i + 1 }
            await output.finish(i)
            try await wait { s.run?.phase == .ready }
            if i % 2 == 1 { s.send(.answer(64), from: s.revision) }
            let stale = s.revision
            center.post(name: name, object: nil)
            s.send(.answer(64), from: stale)
            s.send(.more, from: stale)
            #expect(s.failed && s.run == nil && s.missing == 8 - i % 2)
        }
    }

    @Test func appInvalidationBeforeSceneOrVolumeUpdate() throws {
        let player = TonePlayer(output: ControlledOutput(), center: .init())
        let notes = Guided()
        defer { notes.leave() }
        for inactive in [true, false] {
            notes.update(player: player, active: true, volume: 0.35)
            notes.send(start, from: notes.revision)
            let stale = notes.revision
            player.invalidateSchedule()
            #expect(notes.failed && notes.missing == 8)
            notes.update(player: player, active: !inactive, volume: 0.36)
            notes.update(player: player, active: true, volume: 0.36)
            notes.send(.answer(64), from: stale)
            #expect(notes.stopped && !notes.failed && notes.missing == 8 && notes.run == nil)
        }
    }

    @Test func invalidSetupFailureAndLeaseExclusion() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: .init())
        let s = Guided()
        defer { s.leave() }
        for volume in [0, 0.355, 1.01, .nan, .infinity] {
            s.update(player: player, active: true, volume: volume)
            s.send(start, from: s.revision)
            #expect(s.run == nil && s.percent == nil)
        }
        s.update(player: player, active: true, volume: 0.01)
        s.send(.start { try GuidedNotes(choices: .three, mode: .practice) { .max } }, from: s.revision)
        #expect(s.failed && s.run == nil)
        let lease = UUID()
        #expect(await player.reserveForMonitor(lease))
        s.send(start, from: s.revision)
        #expect(s.failed && s.run == nil && player.ownsMonitor(lease))
        #expect(await output.starts == 0)
        player.releaseMonitor(lease)
        s.send(start, from: s.revision)
        try await wait { await output.starts == 1 }
        await output.finish(0, success: false)
        try await wait { s.failed }
        #expect(s.run == nil && s.missing == 8)
        s.send(start, from: s.revision)
        try await wait { await output.starts == 2 }
        await output.finish(1)
        try await wait { s.run?.phase == .ready }
        #expect(await player.reserveForMonitor(lease))
        #expect(s.run == nil && s.failed)
        player.releaseMonitor(lease)
    }

    @Test func completionExpiresWithoutCancellingNewOwner() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: .init())
        let adaptive = ListeningSession<AdaptivePractice>()
        let notes = Guided()
        defer { adaptive.leave(); notes.leave() }
        adaptive.update(player: player, active: true, volume: 1)
        notes.update(player: player, active: true, volume: 1)
        adaptive.send(.start { AdaptivePractice { 0 } }, from: adaptive.revision)
        notes.send(start, from: notes.revision)
        #expect(notes.run == nil && notes.failed)
        var i = 0
        while i < 16 {
            try await wait { await output.starts == i + 1 }
            await output.finish(i)
            i += 1
            try await wait { adaptive.run?.phase == .ready }
            let pair = try #require(adaptive.run?.pair)
            adaptive.send(.more, from: adaptive.revision)
            #expect(adaptive.run?.phase == .ready)
            adaptive.send(.answer(pair.secondHz > pair.firstHz ? .lower : .higher), from: adaptive.revision)
            if adaptive.run?.phase == .done { break }
            adaptive.send(.more, from: adaptive.revision)
        }
        #expect(i == 5 && adaptive.run?.position.stop == .boundary)
        notes.send(start, from: notes.revision)
        adaptive.update(player: player, active: false, volume: 1)
        #expect(adaptive.run == nil && !adaptive.stopped)
        for j in 5..<13 {
            try await wait { await output.starts == j + 1 }
            await output.finish(j)
            try await wait { notes.run?.phase == .ready }
            notes.send(.answer(64), from: notes.revision)
            if j < 12 { notes.send(.more, from: notes.revision) }
        }
        #expect(notes.run?.report?.correct == 4)
        notes.update(player: player, active: true, volume: 0.5)
        #expect(notes.run == nil && !notes.stopped && notes.missing == nil)
    }
}
