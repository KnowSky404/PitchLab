import Foundation

/// Sine events in milliseconds from one origin, matching src/audio/toneSchedule.ts.
/// Digital peaks describe the generated signal only. Device output is uncalibrated.
struct ToneSchedule: Sendable {
    struct Event: Sendable {
        let onsetMs, durationMs, attackMs, releaseMs, frequencyHz, peakGain: Double
    }

    enum Invalid: Error { case bounds, timing, resolution }

    private struct Segment: Sendable {
        let start, attackEnd, releaseStart, end: Int
        let frequency, amplitude: Double
    }

    private let segments: [Segment]
    let frameCount: Int

    init(_ events: [Event], volume: Int, finishMs: Double? = nil) throws {
        guard (1...32).contains(events.count), (1...100).contains(volume) else { throw Invalid.bounds }
        // Round absolute boundaries once. Never accumulate rounded beat lengths.
        func frame(_ ms: Double) -> Int { Int((ms * Double(ToneWave.rate) / 1000).rounded()) }
        var previous = 0.0
        var lastFrame = 0
        var checked: [Segment] = []
        for event in events {
            let endMs = event.onsetMs + event.durationMs
            guard event.onsetMs >= previous, event.durationMs > 0, endMs <= 20_000,
                  event.attackMs > 0, event.releaseMs > 0,
                  event.attackMs + event.releaseMs <= event.durationMs else { throw Invalid.timing }
            guard (110...880).contains(event.frequencyHz), event.peakGain > 0, event.peakGain <= 0.16
            else { throw Invalid.bounds }
            let amplitude = event.peakGain * Double(volume) / 100 * Double(Int16.max)
            let start = frame(event.onsetMs), end = frame(endMs)
            let attack = frame(event.onsetMs + event.attackMs), release = frame(endMs - event.releaseMs)
            guard (event.onsetMs == previous || start > lastFrame),
                  start < attack, attack <= release, release < end, amplitude >= 0.5
            else { throw Invalid.resolution }
            checked.append(Segment(start: start, attackEnd: attack, releaseStart: release, end: end,
                                   frequency: event.frequencyHz, amplitude: amplitude))
            previous = endMs
            lastFrame = end
        }
        let finish = finishMs ?? previous
        guard finish >= previous, finish <= 20_000 else { throw Invalid.timing }
        frameCount = frame(finish)
        guard finish == previous || frameCount > lastFrame else { throw Invalid.resolution }
        segments = checked
    }

    /// Called off the main actor before activating the audio session. No prefix
    /// is playable if even one event disappears in 16-bit quantization.
    func waveData() throws -> Data {
        try Task.checkCancellation()
        var samples = [Int16](repeating: 0, count: frameCount)
        for segment in segments {
            let step = 2 * Double.pi * segment.frequency / Double(ToneWave.rate)
            let attack = Double(segment.attackEnd - segment.start)
            let release = Double(segment.end - segment.releaseStart)
            var hasSignal = false
            for frame in segment.start..<segment.end {
                if frame.isMultiple(of: 4096) { try Task.checkCancellation() }
                let i = Double(frame - segment.start)
                let ramp = min(1, i / attack, Double(segment.end - frame) / release)
                let sample = Int16((segment.amplitude * ramp * sin(i * step)).rounded())
                samples[frame] = sample.littleEndian
                if sample != 0 { hasSignal = true }
            }
            guard hasSignal else { throw Invalid.resolution }
        }
        try Task.checkCancellation()
        return ToneWave.encode(samples)
    }
}
