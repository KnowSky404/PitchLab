import AVFoundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor @Suite(.serialized)
struct ComparisonSessionTests {
    private func wait(_ condition: @MainActor () async -> Bool) async throws {
        let until = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < until {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for a comparison transition")
        throw ComparisonRound.Invalid.transition
    }

    @Test func immutableSchedule() throws {
        let pair = ComparisonRound.Example.gain.pair
        let wave = try pair.schedule(volume: 50).waveData()
        let samples = wave.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(samples.count == 48000)
        #expect(samples[19200..<28800].allSatisfy { $0 == 0 })
        #expect(samples[..<19200].max() == 1311)
        #expect(samples[28800...].max() == 2621)
        // At 440 Hz, indices 300 and 47100 are nonzero and inside the linear ramps.
        let first = 0.04 * 32767 * 300 / 576 * sin(2 * .pi * 440 * 300 / 48000)
        let last = 0.08 * 32767 * 900 / 1200 * sin(2 * .pi * 440 * 18300 / 48000)
        #expect(samples[300] == Int16(first.rounded()))
        #expect(samples[47100] == Int16(last.rounded()))
    }

    @Test func setupInvalidatesEveryEarlierStartAndPicker() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: NotificationCenter())
        let session = ComparisonSession()
        defer { session.leave() }
        session.update(player: player, active: true, volume: 0.35)
        let initial = session.revision
        session.send(.setup(.pitch(.four), .practice), from: initial)
        let edited = session.revision
        session.send(.setup(.gain, .assessment), from: edited)
        session.send(.setup(.pitch(.two), .practice), from: edited)
        session.send(.start, from: initial)
        session.send(.start, from: edited)
        #expect(session.round == nil && session.difference == .four)
        #expect(await output.starts == 0)
        let current = session.revision
        session.send(.start, from: current)
        session.send(.setup(.pitch(.one), .practice), from: current)
        #expect(session.round?.exercise == .gain && session.round?.mode == .assessment)
        session.update(player: player, active: false, volume: 0.35)
        #expect(session.round == nil && session.missing == 24)
        session.update(player: player, active: true, volume: 0.35)
        session.send(.start, from: session.revision)
        try await wait { await output.starts == 1 }
        session.send(.stop, from: session.revision)
        session.send(.setup(.pitch(.quarter), .practice), from: session.revision)
        session.send(.start, from: session.revision)
        await output.finish(0)
        try await wait { await output.starts == 2 }
        #expect(session.round?.phase == .playing && session.round?.exercise == .pitch(.quarter))
        await output.finish(1)
        try await wait { session.round?.phase == .answer }
    }

    @Test func pendingAndStaleGestures() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: NotificationCenter())
        let session = ComparisonSession()
        defer { session.leave() }
        session.update(player: player, active: true, volume: 0.35)
        let start = session.revision
        session.send(.start, from: start)
        session.send(.start, from: start)
        let original = session.round?.playingPair
        let pending = session.revision
        session.send(.more, from: pending)
        session.send(.answer(.second), from: pending)
        try await wait { await output.starts == 1 }
        #expect(session.round?.exercise == .pitch(.one) && session.round?.answered == 0)
        await output.finish(0)
        try await wait { session.round?.phase == .answer }
        session.send(.answer(.first), from: pending)
        let ready = session.revision
        session.send(.more, from: ready)
        session.send(.more, from: ready)
        try await wait { await output.starts == 2 }
        #expect(session.round?.playingPair == original && session.round?.replays == 1)
        await output.finish(1)
        try await wait { session.round?.phase == .answer }
        session.send(.answer(.second), from: ready)
        #expect(session.round?.answered == 0)
        let valid = session.revision
        session.send(.answer(.first), from: valid)
        session.send(.answer(.second), from: valid)
        #expect(session.round?.answered == 1 && session.round?.feedback?.replays == 1)
        session.send(.more, from: session.revision)
        try await wait { await output.starts == 3 }
        session.send(.stop, from: session.revision)
        #expect(session.missing == 11 && session.round == nil)
        session.send(.demo(.octave), from: session.revision)
        await output.finish(2)
        try await wait { await output.starts == 4 }
        #expect(session.example == .octave && session.round == nil)
        await output.finish(3)
        try await wait { session.example == nil }
        #expect(session.round == nil && !session.failed)
    }

    @Test(arguments: ["route", "reset", "lost", "interruption", "volume", "scene", "monitor", "leave", "replacement"])
    func invalidationBetweenPlays(_ reason: String) async throws {
        // An isolated center avoids broadcasting simulated route events into unrelated tests.
        let output = ControlledOutput()
        let center = NotificationCenter()
        let player = TonePlayer(output: output, center: center)
        let session = ComparisonSession()
        defer { session.leave() }
        session.update(player: player, active: true, volume: 0.35)
        session.send(.setup(.gain, .assessment), from: session.revision)
        session.send(.start, from: session.revision)
        try await wait { await output.starts == 1 }
        await output.finish(0)
        try await wait { session.round?.phase == .answer && !player.isPlaying }
        session.send(.more, from: session.revision)
        #expect(session.round?.phase == .answer && session.round?.canReplay == false)
        let next = ["reset", "volume", "monitor", "lost"].contains(reason)
        if next {
            session.send(.answer(.first), from: session.revision)
            #expect(session.round?.phase == .next && session.round?.feedback == nil)
        }
        let stale = session.revision
        switch reason {
        case "route": center.post(name: AVAudioSession.routeChangeNotification, object: nil)
        case "interruption": center.post(name: AVAudioSession.interruptionNotification, object: nil)
        case "reset": center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        case "lost": center.post(name: AVAudioSession.mediaServicesWereLostNotification, object: nil)
        case "scene": session.update(player: player, active: false, volume: 0.35)
        case "volume": session.update(player: player, active: true, volume: 0.36)
        case "monitor":
            let id = UUID()
            #expect(await player.reserveForMonitor(id))
            session.send(.setup(.gain, .assessment), from: session.revision)
            session.send(.start, from: session.revision)
            #expect(session.failed && session.round == nil && player.ownsMonitor(id))
            player.releaseMonitor(id)
        case "replacement":
            player.play(frequency: 440, volume: 0.3)
            try await wait { await output.starts == 2 }
            session.leave()
            #expect(player.isPlaying)
            await output.finish(1)
            try await wait { !player.isPlaying }
        default: session.leave()
        }
        session.send(.answer(.first), from: stale)
        session.send(.more, from: stale)
        #expect(session.round == nil)
        if !["leave", "replacement", "monitor"].contains(reason) { #expect(session.missing == (next ? 23 : 24)) }
    }

    @Test func failureAndLateCompletionNeverOpenAnswers() async throws {
        let output = ControlledOutput()
        let player = TonePlayer(output: output, center: NotificationCenter())
        let session = ComparisonSession()
        defer { session.leave() }
        for level in [0, 1.01, .nan, 0.251] {
            session.update(player: player, active: true, volume: level)
            session.send(.setup(.gain, .practice), from: session.revision)
            session.send(.start, from: session.revision)
            #expect(session.round == nil && session.percent == nil)
        }
        session.update(player: player, active: true, volume: 0.01)
        session.send(.setup(.gain, .practice), from: session.revision)
        session.send(.start, from: session.revision)
        try await wait { await output.starts == 1 }
        await output.finish(0, success: false)
        try await wait { session.failed }
        #expect(session.missing == 12 && session.round == nil)
        session.send(.setup(.gain, .assessment), from: session.revision)
        session.send(.start, from: session.revision)
        try await wait { await output.starts == 2 }
        session.update(player: player, active: false, volume: 0.01)
        await output.finish(1)
        session.update(player: player, active: true, volume: 0.01)
        #expect(session.missing == 24 && session.round == nil && !player.isPlaying)
    }
}
