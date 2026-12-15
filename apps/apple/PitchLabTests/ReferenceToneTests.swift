import AVFoundation
import Testing
@testable import PitchLab

struct ReferenceToneTests {
    @Test func rejectsUnsafeParameters() {
        for hz in [0, -1, 24_000, 48_000, Double.nan, .infinity, -.infinity] {
            #expect(ReferenceTone(frequency: hz, volume: 0.35) == nil)
        }
        for level in [-0.01, 1.01, Double.nan, .infinity, -.infinity] {
            #expect(ReferenceTone(frequency: 440, volume: level) == nil)
        }
    }

    @Test func decodesAsTwoSecondsOfMonoPCM() throws {
        let tone = try #require(ReferenceTone(frequency: 440, volume: 0.35))
        let decoder = try AVAudioPlayer(data: tone.waveData())
        #expect(decoder.duration == 2)
        #expect(decoder.numberOfChannels == 1)
        #expect(decoder.format.sampleRate == 48_000)
        #expect(decoder.numberOfLoops == 0)
    }

    @Test func playsA4WithSoftEdgesAndConservativePeak() throws {
        let tone = try #require(ReferenceTone(frequency: 440, volume: 0.35))
        let data = tone.waveData()
        try #require(data.count == 44 + 96_000 * 2)
        let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let peak = Double(Int16.max) * 0.16 * 0.35
        let crossings = zip(samples, samples.dropFirst()).filter { $0 <= 0 && $1 > 0 }
        #expect(crossings.count == 880)
        #expect(samples.first == 0)
        #expect(samples.last == 0)
        #expect(samples.allSatisfy { abs(Double($0)) <= peak.rounded() })
        // Inspect peaks around 6 ms into attack, sustain, and 17.5 ms before the end.
        let attack = samples[240..<336].map { abs(Double($0)) }.max() ?? 0
        let sustain = samples[48_000..<48_120].map { abs(Double($0)) }.max() ?? 0
        let release = samples[95_112..<95_208].map { abs(Double($0)) }.max() ?? 0
        #expect((0.4...0.6).contains(attack / peak))
        #expect((0.99...1.01).contains(sustain / peak))
        #expect((0.45...0.55).contains(release / peak))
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
    @Test func routeLossAndReplayDuringPlayback() async throws {
        let player = TonePlayer()
        func waitForOutput(_ expected: Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(5)
            while await player.rendering != expected && ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(20))
            }
            let actual = await player.rendering
            try #require(actual == expected)
        }

        defer { player.stop() }
        player.play(frequency: 440, volume: 0.05)
        try await waitForOutput(true)
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue]
        )
        #expect(!player.isPlaying)
        try await waitForOutput(false)
        player.play(frequency: 330, volume: 0.05)
        try await waitForOutput(true)
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil)
        #expect(!player.isPlaying)
        player.play(frequency: 550, volume: 0.05)
        try await Task.sleep(for: .milliseconds(150))
        try await waitForOutput(true)
        player.stop()
        try await waitForOutput(false)
        #expect(!player.failed)
    }
}
