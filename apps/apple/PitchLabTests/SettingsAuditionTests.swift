import Foundation
import Testing
@testable import PitchLab

struct SettingsWaveformTests {
    @Test func a4MatchesWebReferenceAndSelectedGain() throws {
        for level in [0.01, 0.04, 0.05, 0.35, 0.61, 1.0] {
            let tone = try #require(ReferenceTone.settingsA4(volume: level))
            let data = tone.waveData()
            try #require(data.count == 44 + 39_360 * 2) // 820 ms at 48 kHz
            let samples = data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
            #expect(samples.first == 0 && samples.last == 0)
            let peak = samples.map { abs(Int($0)) }.max() ?? 0
            #expect(peak == Int((Double(Int16.max) * 0.16 * level).rounded()))
            // Count 440 Hz cycles in half a second away from the envelope edges.
            let middle = samples[4_800...28_800]
            let crossings = zip(middle, middle.dropFirst()).filter { $0 <= 0 && $1 > 0 }
            #expect(crossings.count == 220)
        }
        for invalid in [0, 0.009, 1.01, Double.nan, .infinity, -.infinity] {
            #expect(ReferenceTone.settingsA4(volume: invalid) == nil)
        }
    }

}

struct SettingsAuditionTests {
    @MainActor
    @Test func rejectedPreviewCannotTakeTheMonitorLeaseOrPolluteExplorer() async throws {
        let player = TonePlayer()
        let token = UUID()
        let reserved = await player.reserveForMonitor(token)
        try #require(reserved)
        player.auditionA4(volume: 0.35)
        #expect(player.audition == .failed)
        #expect(!player.isPlaying && !player.failed)
        player.stopAudition()
        #expect(player.ownsMonitor(token))
        #expect(player.audition == .idle)
        player.releaseMonitor(token)
    }

    @MainActor
    @Test func cancellationOnlyStopsAnOwnedPreview() {
        // No suspension: cancel every pending output before its main-actor task can start.
        let player = TonePlayer()
        defer { player.stop() }
        player.auditionA4(volume: .nan)
        #expect(player.audition == .failed)
        #expect(!player.isPlaying && !player.failed)
        player.auditionA4(volume: 0.35)
        player.auditionA4(volume: .nan)
        #expect(player.audition == .playing && player.isPlaying)
        player.stopAudition()
        #expect(player.audition == .idle && !player.isPlaying)
        player.auditionA4(volume: 0.35)
        player.play(frequency: 220, volume: 0.05)
        player.stopAudition()
        #expect(player.audition == .idle && player.isPlaying)
    }
}
