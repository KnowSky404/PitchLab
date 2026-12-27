import AVFoundation
import CryptoKit
import Testing
@testable import PitchLab

private func tone(
    _ onset: Double = 0, hz: Double = 440, gain: Double = 0.12, duration: Double = 400,
    attack: Double = 12, release: Double = 25
) -> ToneSchedule.Event {
    .init(onsetMs: onset, durationMs: duration, attackMs: attack,
          releaseMs: release, frequencyHz: hz, peakGain: gain)
}

struct ToneScheduleTests {
    private func pcm(_ schedule: ToneSchedule) throws -> [Int16] {
        let data = try schedule.waveData()
        let decoder = try AVAudioPlayer(data: data)
        #expect(decoder.format.sampleRate == 48_000 && decoder.numberOfChannels == 1)
        #expect(data.count == schedule.frameCount * 2 + 44)
        #expect(abs(decoder.duration * 48_000 - Double(schedule.frameCount)) < 0.5)
        return data.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }

    @Test func exactLegacyBytes() throws {
        // SHA-256 of the untouched renderer at ab80e6cf, including WAV headers.
        let single = try #require(ReferenceTone(frequency: 440, volume: 0.35))
        let pair = try #require(ReferenceTone(firstHz: 500, secondHz: 750, volume: 0.35))
        let matching = try #require(ReferenceTone(matchingHz: 440, volume: 0.35))
        func digest(_ tone: ReferenceTone) -> String {
            SHA256.hash(data: tone.waveData()).map { String(format: "%02x", $0) }.joined()
        }
        #expect(digest(single) == "d584179b7f9ebf8ae5a1bd91a762a8291a19b543632f8c143f62f54e259c3ffd")
        #expect(digest(pair) == "5e5c5be4211e4e96a32e3236781dc33329e63d8bf1901b5771f74c3ca821eb4f")
        #expect(digest(matching) == digest(single))
    }

    @Test func rejectsWholePlanBeforeRendering() {
        for value in [0, -1, Double.nan, .infinity, -.infinity, .greatestFiniteMagnitude, .leastNonzeroMagnitude] {
            for invalid in [tone(hz: value), tone(gain: value), tone(duration: value),
                            tone(attack: value), tone(release: value)] {
                #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([invalid], volume: 100) }
            }
            #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone()], volume: 50, finishMs: value) }
            #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone(), tone(value)], volume: 50) }
        }
        for invalid in [tone(-1), tone(hz: 109.99), tone(hz: 881), tone(gain: 0.160001),
                        tone(duration: 36), tone(duration: 20_001), tone(attack: 0.001), tone(release: 0.001)] {
            #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([invalid], volume: 35) }
        }
        for volume in [Int.min, -1, 0, 101, Int.max] {
            #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone()], volume: volume) }
        }
        for finish in [399.99, 400.001, 20_000.1] {
            #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone()], volume: 100, finishMs: finish) }
        }
        #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([], volume: 50) }
        #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone(), tone(399.99)], volume: 50) }
        #expect(throws: ToneSchedule.Invalid.self) { try ToneSchedule([tone(), tone(400.001)], volume: 50) }
        #expect(throws: ToneSchedule.Invalid.self) {
            try ToneSchedule((0..<33).map { tone(Double($0 * 400)) }, volume: 1)
        }
    }

    @Test func quantizationCannotSilentlyDropAnEvent() throws {
        let tiny = tone(400, hz: 110, gain: 0.00002, duration: 0.1, attack: 0.04, release: 0.04)
        let schedule = try ToneSchedule([tone(), tiny], volume: 100)
        #expect(throws: ToneSchedule.Invalid.self) { try schedule.waveData() }
    }

    @Test func webScheduleEndpointsAreFrozenAtPreparation() throws {
        // Same boundary fixture as tests/tone-schedule.test.ts.
        var events = [tone(hz: 110, gain: 0.08), tone(600, hz: 880, gain: 0.16)]
        let plan = try ToneSchedule(events, volume: 35)
        events.removeAll()
        let samples = try pcm(plan)
        #expect(samples.count == 48_000)
        for (offset, cycles, peak) in [(0, 44, 917), (28_800, 352, 1835)] {
            let wave = samples[offset..<(offset + 19_200)]
            let crossings = zip(wave, wave.dropFirst()).filter { $0 <= 0 && $1 > 0 }
            #expect(crossings.count == cycles)
            #expect(wave.map { abs(Int($0)) }.max() == peak)
        }
    }

    @Test func comparisonGainAndEnvelope() throws {
        let plan = try ToneSchedule([tone(gain: 0.08), tone(600, gain: 0.16)], volume: 35)
        let samples = try pcm(plan)
        #expect(samples.count == 48_000)
        #expect(samples[19_200..<28_800].allSatisfy { $0 == 0 })
        #expect(try plan.waveData() == plan.waveData())
        for (offset, gain) in [(0, 0.08), (28_800, 0.16)] {
            let peak = 32767.0 * gain * 0.35
            // Independent linear envelope at 48 samples/ms, absolute time.
            let matches = (0..<19_200).allSatisfy { i in
                let ms = Double(i) / 48
                let envelope = min(1, ms / 12, (400 - ms) / 25)
                let expected = sin(2 * .pi * 440 * ms / 1000) * peak * envelope
                return abs(Double(samples[offset + i]) - expected) <= 0.500001
            }
            #expect(matches)
        }
    }

    @Test func thirtyTwoEventsAndMaximumDuration() throws {
        let events = (0..<32).map { tone(Double($0 * 625), hz: $0 == 0 ? 110 : 880, gain: 0.16, duration: 625) }
        let plan = try ToneSchedule(events, volume: 100, finishMs: 20_000)
        let samples = try pcm(plan)
        #expect(samples.count == 960_000)
        #expect(samples.allSatisfy { abs(Int($0)) <= 5243 })
        #expect(samples[930_001] != 0)
        #expect(try ToneRequest.schedule(plan).watchdog(decodedSeconds: 20) == .seconds(24))
    }

    @Test func commonOriginAndFractionalBeatDeadlines() throws {
        // Web patterns.ts and beat.ts at 90 BPM. The onsets repeat at
        // 32,000-frame multiples, including the half- and quarter-beat offsets.
        for (beats, end) in [([0.0, 1, 2.5, 3, 5, 6, 7, 8], 9), ([0.0, 1, 2, 3, 3.75], 5),
                             ([0.0, 1, 2, 3, 4.25], 5)] {
            let events = beats.map { tone($0 * 60_000 / 90, duration: 60) }
            let plan = try ToneSchedule(events, volume: 100, finishMs: Double(end * 60_000) / 90)
            let samples = try pcm(plan)
            #expect(samples.count == end * 32_000)
            var last = 0
            for beat in beats {
                let start = Int(beat * 32_000)
                #expect(samples[last...start].allSatisfy { $0 == 0 })
                #expect(samples[start + 2] != 0)
                #expect(samples[start + 2879] != 0)
                last = start + 2880
            }
            #expect(samples[last...].allSatisfy { $0 == 0 })
        }
    }

    @Test func distanceAndBoundaryRounding() throws {
        let events = [0.0, 600, 1600, 2200].map { tone($0) }
        let plan = try ToneSchedule(events, volume: 1)
        let samples = try pcm(plan)
        #expect(samples.count == 124_800)
        for start in [0, 28_800, 76_800, 105_600] {
            #expect(samples[start] == 0 && samples[start + 576] != 0)
        }
        let edge = try ToneSchedule([tone(1.011, duration: 37)], volume: 100, finishMs: 38.04)
        #expect(edge.frameCount == 1826)
        let rounded = try pcm(edge)
        #expect(rounded[0...49].allSatisfy { $0 == 0 })
        #expect(rounded[51] != 0 && rounded.last == 0)
    }

    @Test func watchdogUsesOnlyVerifiedDuration() throws {
        for seconds in [4.0, 6.0] {
            let request = ToneRequest.schedule(try ToneSchedule([tone()], volume: 20, finishMs: seconds * 1000))
            let decoder = try AVAudioPlayer(data: request.waveData())
            #expect(try request.watchdog(decodedSeconds: decoder.duration) == .seconds(seconds + 4))
            for invalid in [seconds - 0.001, seconds + 0.001, .infinity, .nan, -1] {
                #expect(throws: ToneSchedule.Invalid.self) { try request.watchdog(decodedSeconds: invalid) }
            }
        }
    }
}
