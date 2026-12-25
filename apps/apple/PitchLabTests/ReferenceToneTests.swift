import AVFoundation
import Testing
@testable import PitchLab

// The playback tests share the process audio session and post interruption notifications.
@Suite(.serialized)
struct ReferenceToneTests {
    @Test func rejectsUnsafeParameters() {
        for hz in [0, -1, 24_000, 48_000, Double.nan, .infinity, -.infinity] {
            #expect(ReferenceTone(frequency: hz, volume: 0.35) == nil)
        }
        for level in [-0.01, 1.01, Double.nan, .infinity, -.infinity] {
            #expect(ReferenceTone(frequency: 440, volume: level) == nil)
        }
    }

    @Test func explorerDecodesAs820MillisecondsOfMonoPCM() throws {
        let tone = try #require(ReferenceTone(frequency: 440, volume: 0.35))
        let decoder = try AVAudioPlayer(data: tone.waveData())
        #expect(abs(decoder.duration - 0.820) < 1e-6)
        #expect(decoder.numberOfChannels == 1)
        #expect(decoder.format.sampleRate == 48_000)
        #expect(decoder.numberOfLoops == 0)
    }

    @Test func playsA4WithSoftEdgesAndConservativePeak() throws {
        let tone = try #require(ReferenceTone(frequency: 440, volume: 0.35))
        let data = tone.waveData()
        try #require(data.count == 44 + 39_360 * 2)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let peak = Double(Int16.max) * 0.16 * 0.35
        // The full 820 ms ends mid-cycle. Measure an exact 500 ms inside the sustain.
        let middle = samples[4_800...28_800]
        let crossings = zip(middle, middle.dropFirst()).filter { $0 <= 0 && $1 > 0 }
        #expect(crossings.count == 220)
        #expect(samples.first == 0)
        #expect(samples.last == 0)
        #expect(samples.allSatisfy { abs(Double($0)) <= peak.rounded() })
        // Inspect peaks around 6 ms into attack, sustain, and 17.5 ms before the end.
        let attack = samples[240..<336].map { abs(Double($0)) }.max() ?? 0
        let sustain = samples[19_200..<19_320].map { abs(Double($0)) }.max() ?? 0
        let release = samples[38_472..<38_568].map { abs(Double($0)) }.max() ?? 0
        #expect((0.4...0.6).contains(attack / peak))
        #expect((0.99...1.01).contains(sustain / peak))
        #expect((0.45...0.55).contains(release / peak))
    }

    @Test func directionPairHasExactTimingGainAndIdenticalReplay() throws {
        // At 48 kHz the two periods are exactly 96 and 64 frames.
        let pair = try #require(ReferenceTone(firstHz: 500, secondHz: 750, volume: 0.35))
        let data = pair.waveData()
        let replay = try #require(ReferenceTone(firstHz: 500, secondHz: 750, volume: 0.35))
        #expect(replay.waveData() == data)
        let decoder = try AVAudioPlayer(data: data)
        #expect(decoder.duration == 1)
        #expect(decoder.format.sampleRate == 48_000)
        #expect(decoder.numberOfChannels == 1)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        try #require(samples.count == 48_000)
        #expect(samples[19_200..<28_800].allSatisfy { $0 == 0 })
        let peak = Double(Int16.max) * 0.16 * 0.35
        for (start, period, cycles) in [(0, 96, 200), (28_800, 64, 300)] {
            let tone = samples[start..<(start + 19_200)]
            #expect(tone.first == 0)
            #expect(tone.last == 0)
            let crossings = zip(tone, tone.dropFirst()).filter { $0 <= 0 && $1 > 0 }
            #expect(crossings.count == cycles)
            // Check every positive and negative peak through the 576/1200 frame ramps.
            let peaks = stride(from: period / 4, to: 19_200, by: period / 2)
            #expect(peaks.allSatisfy { i in
                let expected = peak * min(1, Double(i) / 576, Double(19_199 - i) / 1_200)
                return abs(abs(Double(tone[start + i])) - expected) <= 0.5
            })
        }
    }

    @MainActor
    @Test func invalidPlayFailsWithoutStartingAndStopIsIdempotent() {
        let player = TonePlayer()
        #expect(!player.isPlaying)
        #expect(!player.failed)
        player.play(frequency: .nan, volume: 0.35)
        #expect(player.failed)
        #expect(!player.isPlaying)
        player.stop()
        player.stop()
        #expect(!player.failed)
        #expect(!player.isPlaying)
    }

    @MainActor
    @Test func interruptionCancelsPendingReplays() async throws {
        let player = TonePlayer()
        player.play(frequency: 440, volume: 0.1)
        player.play(frequency: 660, volume: 0.1)
        #expect(player.isPlaying)
        NotificationCenter.default.post(
            name: AVAudioSession.interruptionNotification,
            object: nil,
            userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
        )
        #expect(!player.isPlaying)
        try await Task.sleep(for: .milliseconds(100))
        #expect(!player.isPlaying)
        #expect(!player.failed)
    }

    @MainActor
    private func waitUntil(_ condition: @MainActor () async -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(6)
        while ContinuousClock.now < deadline {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        let ready = await condition()
        try #require(ready)
    }

    @MainActor
    @Test func onlyNaturalPairCompletionCanUnlockAnAnswer() async throws {
        let player = TonePlayer()
        defer { player.stop() }
        var results: [Bool] = []
        func play() {
            player.playPair(firstHz: 440, secondHz: 660, volume: 0.05) { results.append($0) }
        }
        play()
        try await waitUntil { await player.rendering }
        play()
        try await waitUntil { results.count >= 1 }
        #expect(results == [false])
        try await waitUntil { await player.rendering }
        #expect(player.isPlaying)
        try await waitUntil { !player.isPlaying }
        #expect(results == [false, true])
        #expect(!player.failed)
        player.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(results == [false, true])
    }

    @MainActor
    @Test func interruptionAndStopCancelPairExactlyOnce() async throws {
        let player = TonePlayer()
        defer { player.stop() }
        var results: [Bool] = []
        player.playPair(firstHz: 330, secondHz: 220, volume: 0.05) { results.append($0) }
        try await waitUntil { await player.rendering }
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil)
        #expect(!player.isPlaying)
        player.playPair(firstHz: 220, secondHz: 330, volume: 0.05) { results.append($0) }
        player.stop()
        player.stop()
        try await waitUntil { results.count >= 2 }
        try await waitUntil { !(await player.rendering) }
        #expect(results == [false, false])
        #expect(!player.isPlaying)
        #expect(!player.failed)
    }

    @MainActor
    @Test func invalidOrMutedPairNeverPlays() async throws {
        let player = TonePlayer()
        var results: [Bool] = []
        for (first, second, level) in [(Double.nan, 220.0, 0.35), (220, 24_000, 0.35), (330, 220, 0)] {
            player.playPair(firstHz: first, secondHz: second, volume: level) { results.append($0) }
            #expect(!player.isPlaying)
            #expect(player.failed)
        }
        try await waitUntil { results.count >= 3 }
        #expect(results == [false, false, false])
    }

    @MainActor
    @Test func routeLossAndReplayDuringPlayback() async throws {
        let player = TonePlayer()

        defer { player.stop() }
        player.play(frequency: 440, volume: 0.05)
        try await waitUntil { await player.rendering }
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
        )
        #expect(!player.isPlaying)
        try await waitUntil { !(await player.rendering) }
        player.play(frequency: 330, volume: 0.05)
        try await waitUntil { await player.rendering }
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil)
        #expect(!player.isPlaying)
        player.play(frequency: 550, volume: 0.05)
        try await Task.sleep(for: .milliseconds(150))
        try await waitUntil { await player.rendering }
        player.stop()
        try await waitUntil { !(await player.rendering) }
        #expect(!player.failed)
    }
}
