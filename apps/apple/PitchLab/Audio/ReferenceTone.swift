import Foundation
import PitchLabCore

/// An Explorer tone, vocal reference or Pitch Direction v1 pair. The peak is digital gain, not loudness.
struct ReferenceTone {
    private let frequency: Double
    private let secondHz: Double?
    private let volume: Double
    // Free listening follows Web Explorer. Matching supplies its own protocol duration.
    private var singleMs = 820

    private static func valid(_ hz: Double) -> Bool {
        hz > 0 && hz < Double(ToneWave.rate) / 2
    }

    init?(frequency: Double, volume: Double) {
        guard Self.valid(frequency), (0...1).contains(volume) else { return nil }
        self.frequency = frequency
        self.secondHz = nil
        self.volume = volume
    }

    static func settingsA4(volume: Double) -> ReferenceTone? {
        ReferenceTone(matchingHz: 440, volume: volume)
    }

    init?(matchingHz: Double, volume: Double) {
        guard (65...1000).contains(matchingHz), (0.01...1).contains(volume) else { return nil }
        self.init(frequency: matchingHz, volume: volume)
        singleMs = VocalRound.referenceMs
    }

    init?(firstHz: Double, secondHz: Double, volume: Double) {
        guard Self.valid(firstHz), Self.valid(secondHz), (0.01...1).contains(volume) else { return nil }
        self.frequency = firstHz
        self.secondHz = secondHz
        self.volume = volume
    }

    /// Place both tones in one buffer so scheduling latency cannot alter the gap.
    func waveData() -> Data {
        let rate = ToneWave.rate
        let toneFrames = rate * (secondHz == nil ? singleMs : 400) / 1000
        let gap = rate * 200 / 1000
        let count = secondHz == nil ? toneFrames : 2 * toneFrames + gap
        let attack = rate * 12 / 1000
        let release = rate * (secondHz == nil ? 35 : 25) / 1000
        let amplitude = Double(Int16.max) * 0.16 * volume
        var samples = [Int16](repeating: 0, count: count)
        func render(_ hz: Double, offset: Int) {
            let step = 2 * Double.pi * hz / Double(rate)
            for i in 0..<toneFrames {
                let ramp = min(1, Double(i) / Double(attack), Double(toneFrames - 1 - i) / Double(release))
                samples[offset + i] = Int16((amplitude * ramp * sin(Double(i) * step)).rounded()).littleEndian
            }
        }
        render(frequency, offset: 0)
        if let secondHz { render(secondHz, offset: toneFrames + gap) }

        return ToneWave.encode(samples)
    }
}

/// Little-endian mono PCM shared by reference tones and exercise schedules.
enum ToneWave {
    static let rate = 48_000

    static func encode(_ samples: [Int16]) -> Data {
        let count = samples.count
        var data = Data(capacity: 44 + count * 2)
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(UInt32(36 + count * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16)) // PCM format chunk length
        append(UInt16(1)) // linear PCM
        append(UInt16(1)) // mono
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2)) // bytes per frame
        append(UInt16(16)) // bits per sample
        data.append(contentsOf: "data".utf8)
        append(UInt32(count * 2))
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
