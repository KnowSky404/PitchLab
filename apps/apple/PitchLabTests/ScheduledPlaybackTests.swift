import AVFoundation
import Testing
@testable import PitchLab

/// Intentionally allow the simulated delegate to deliver success after
/// cancellation. The main actor must still reject that superseded result.
private actor ControlledOutput: ToneSink {
    private var signals: [AsyncStream<Bool>.Continuation] = []
    var starts: Int { signals.count }
    private(set) var rendering = false
    private(set) var resets = 0

    func play(_ request: ToneRequest) async throws {
        let data = try request.waveData()
        let decoded = try AVAudioPlayer(data: data)
        let allowance = try request.watchdog(decodedSeconds: decoded.duration)
        let (results, signal) = AsyncStream<Bool>.makeStream()
        signals.append(signal)
        rendering = true
        defer { rendering = false }
        // Deliberately independent of the cancelled caller, with a finite timeout.
        try await Task {
            try await ToneOutput.awaitCompletion(results, signal: signal, deadline: .now + allowance)
        }.value
    }

    func finish(_ index: Int, success: Bool = true) {
        signals[index].yield(success)
        signals[index].finish()
    }

    func stop(fade: Bool) { if !fade { resets += 1 } }
    func releaseSession() {}
}

@MainActor
@Suite(.serialized)
struct ScheduledPlaybackTests {
    private func plan() throws -> ToneSchedule {
        try ToneSchedule([
            .init(onsetMs: 0, durationMs: 60, attackMs: 12, releaseMs: 25, frequencyHz: 440, peakGain: 0.12)
        ], volume: 20, finishMs: 6000)
    }

    private func waitUntil(_ condition: @MainActor () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while ContinuousClock.now < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        let ready = await condition()
        try #require(ready)
    }

    @Test func requiresDelegateSuccessBeforeDeadline() async throws {
        let (empty, noCallback) = AsyncStream<Bool>.makeStream()
        await #expect(throws: ToneOutput.PlaybackError.self) {
            try await ToneOutput.awaitCompletion(empty, signal: noCallback, deadline: .now + .milliseconds(20))
        }
        let (late, callback) = AsyncStream<Bool>.makeStream()
        callback.yield(true)
        await #expect(throws: ToneOutput.PlaybackError.self) {
            try await ToneOutput.awaitCompletion(late, signal: callback, deadline: .now - .seconds(1))
        }
        let (decodeError, delegate) = AsyncStream<Bool>.makeStream()
        delegate.finish()
        await #expect(throws: ToneOutput.PlaybackError.self) {
            try await ToneOutput.awaitCompletion(decodeError, signal: delegate, deadline: .now + .seconds(1))
        }
    }

    @Test func replacementAndLateCallbacksSettleOnlyOwnRequest() async throws {
        let sink = ControlledOutput()
        let player = TonePlayer(output: sink)
        defer { player.stop() }
        var results = [Bool]()
        let schedule = try plan()
        let old = player.playSchedule(schedule) { results.append($0) }
        try await waitUntil { await sink.starts == 1 }
        let current = player.playSchedule(schedule) { results.append($0) }
        #expect(old != current && results.isEmpty)
        await sink.finish(0)
        try await waitUntil { await sink.starts == 2 }
        player.stopSchedule(ownedBy: old)
        await sink.finish(0)
        #expect(results == [false] && player.isPlaying)
        await sink.finish(1)
        try await waitUntil { results.count == 2 }
        #expect(results == [false, true] && !player.isPlaying && !player.failed)
        player.playSchedule(schedule) { results.append($0) }
        try await waitUntil { await sink.starts == 3 }
        await sink.finish(2, success: false)
        try await waitUntil { results.count == 3 }
        #expect(results == [false, true, false] && player.failed)
    }

    @Test(arguments: ["stop", "context", "owner", "interruption", "route", "reset", "lost"])
    func interruptionCannotBecomeSuccess(_ reason: String) async throws {
        let sink = ControlledOutput()
        let player = TonePlayer(output: sink)
        defer { player.stop() }
        var results = [Bool]()
        let id = player.playSchedule(try plan()) { results.append($0) }
        try await waitUntil { await sink.starts == 1 }
        switch reason {
        case "stop": player.stop()
        case "context": player.invalidateSchedule()
        case "owner": player.stopSchedule(ownedBy: id)
        case "interruption": NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil)
        case "route":
            NotificationCenter.default.post(name: AVAudioSession.routeChangeNotification, object: nil,
                userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
        case "reset": NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        default: NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereLostNotification, object: nil)
        }
        #expect(!player.isPlaying)
        await sink.finish(0)
        try await waitUntil { !results.isEmpty }
        #expect(results == [false] && !player.failed)
        if ["interruption", "route", "reset", "lost"].contains(reason) {
            try await waitUntil { await sink.resets > 0 }
        }
    }

    @Test func captureOwnershipAndLegacyReplacement() async throws {
        let sink = ControlledOutput()
        let player = TonePlayer(output: sink)
        defer { player.stop() }
        var results = [Bool]()
        let schedule = try plan()
        let old = player.playSchedule(schedule) { results.append($0) }
        try await waitUntil { await sink.starts == 1 }
        let lease = UUID()
        let request = Task { await player.reserveForMonitor(lease) }
        try await waitUntil { player.ownsMonitor(lease) }
        await sink.finish(0)
        let acquired = await request.value
        #expect(acquired && results == [false])
        player.playSchedule(schedule) { results.append($0) }
        #expect(player.ownsMonitor(lease) && !player.isPlaying)
        #expect(await sink.starts == 1)
        player.releaseMonitor(lease)
        player.playPair(firstHz: 440, secondHz: 660, volume: 0.1) { results.append($0) }
        try await waitUntil { await sink.starts == 2 }
        player.stopSchedule(ownedBy: old)
        player.invalidateSchedule()
        #expect(player.isPlaying)
        await sink.finish(1)
        try await waitUntil { results.count == 3 }
        #expect(results == [false, false, true])
    }
}
