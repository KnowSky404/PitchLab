import Foundation

/// A bounded, unscored Explorer tone. The digital peak is not a loudness estimate.
struct ReferenceTone {
    let frequency: Double
    let volume: Double

    init?(frequency: Double, volume: Double) {
        guard frequency > 0, frequency < 24_000, (0...1).contains(volume) else { return nil }
        self.frequency = frequency
        self.volume = volume
    }

    /// AVAudioPlayer accepts encoded audio. Keep the entire mono PCM WAV in memory.
    func waveData() -> Data {
        let rate = 48_000
        let count = 2 * rate
        let attack = rate * 12 / 1000
        let release = rate * 35 / 1000
        let amplitude = Double(Int16.max) * 0.16 * volume
        let step = 2 * Double.pi * frequency / Double(rate)
        var samples = [Int16](repeating: 0, count: count)
        for i in samples.indices {
            let ramp = min(1, Double(i) / Double(attack), Double(count - 1 - i) / Double(release))
            samples[i] = Int16((amplitude * ramp * sin(Double(i) * step)).rounded()).littleEndian
        }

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
