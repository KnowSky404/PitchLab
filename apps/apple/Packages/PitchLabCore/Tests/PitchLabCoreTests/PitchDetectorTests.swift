import Foundation
import Testing
@testable import PitchLabCore

struct PitchDetectorTests {
    private static func frame(_ detector: PitchDetector, _ wave: (Double) -> Double) -> [Float] {
        (0..<detector.frameSampleCount).map { Float(wave(Double($0) / detector.sampleRate - 0.032)) }
    }

    @Test(arguments: [16_000.0, 44_100, 48_000, 96_000])
    func cleanSynthBenchmark(rate: Double) throws {
        var detector = try PitchDetector(sampleRate: rate)
        #expect(detector.frameSampleCount == Int((rate * 0.064).rounded()))
        #expect(detector.hopSampleCount == Int((rate * 0.040).rounded()))
        for f in [65.0, 70, 98, 147, 220, 330, 440, 660, 880, 999, 1000] {
            for variant in 0..<4 {
                let input = Self.frame(detector) { t in
                    let angle = 2 * Double.pi * f * t
                    switch variant {
                    case 0: return 0.4 * sin(angle)
                    case 1: return 0.3 * sin(angle) + 0.25 * sin(2 * angle) + 0.18 * sin(3 * angle) + 0.1 * sin(5 * angle)
                    case 2: return 0.1 * sin(angle) + 0.6 * sin(2 * angle)
                    default: return 0.3 * sin(angle * 1.0001)
                    }
                }
                let result = try detector.analyze(input)
                let hz = try #require(result.frequencyHz)
                #expect(result.confidence >= PitchDetector.minConfidence)
                #expect(try Pitch.absoluteCents(actual: hz, target: f) < 10)
            }
        }
        for variant in 0..<2 {
            let input = Self.frame(detector) { t in
                let phase = variant == 0 ? 220 * t + 60 * t * t : 220 * t + 0.15 * cos(32 * t)
                return 0.4 * sin(2 * Double.pi * phase)
            }
            let hz = try #require(try detector.analyze(input).frequencyHz)
            #expect(try Pitch.absoluteCents(actual: hz, target: 220) < 30)
        }
    }

    @Test(arguments: [16_000.0, 44_100, 48_000, 96_000])
    func distinguishWeakFundamentalsAndTrueOctaves(rate: Double) throws {
        var detector = try PitchDetector(sampleRate: rate)
        for midi in 36...83 {
            let f = try Pitch.midiToHz(Double(midi))
            for phase in [0.0, 1, 2] {
                for fundamental in [1.0, 0.2, 0.05, 0] {
                    let input = Self.frame(detector) { t in
                        let angle = 2 * Double.pi * f * (t + 0.032)
                        return 0.4 * (fundamental * sin(angle + phase) + sin(2 * angle))
                    }
                    let reading = try detector.analyze(input)
                    let expected = fundamental == 0 ? f * 2 : f
                    if expected > PitchDetector.maxHz {
                        #expect(!reading.isVoiced)
                    } else {
                        let hz = try #require(reading.frequencyHz)
                        #expect(try Pitch.absoluteCents(actual: hz, target: expected) < 10)
                    }
                }
            }
        }
    }

    @Test(arguments: [16_000.0, 44_100, 48_000, 96_000])
    func invalidAndUnvoicedFramesDoNotLeakPreviousResult(rate: Double) throws {
        for rate in [15_999.0, 96_001, .infinity, .nan] {
            #expect(throws: PitchDetector.InputError.unsupportedSampleRate) {
                try PitchDetector(sampleRate: rate)
            }
        }
        var detector = try PitchDetector(sampleRate: rate)
        #expect(throws: PitchDetector.InputError.wrongFrameLength) { try detector.analyze([]) }
        #expect(throws: PitchDetector.InputError.wrongFrameLength) {
            try detector.analyze([Float](repeating: 0, count: detector.frameSampleCount + 1))
        }
        let valid = Self.frame(detector) { 0.5 * sin(2 * Double.pi * 440 * $0) }
        let baseline = try detector.analyze(valid)
        #expect(baseline.isVoiced)
        var bad = valid
        bad[bad.count - 1] = .nan
        #expect(try detector.analyze(bad).frequencyHz == nil)
        bad[bad.count - 1] = 1
        #expect(try detector.analyze(bad).frequencyHz == nil)
        var seed: UInt64 = 234
        let noise = Self.frame(detector) { _ in
            seed = (seed * 16_807) % 2_147_483_647
            return Double(seed) / 2_147_483_647 - 0.5
        }
        #expect(try detector.analyze(noise).frequencyHz == nil)
        for (f, amplitude) in [(0.0, 0.0), (220, 0.001), (45, 0.4), (1_100, 0.5), (1_400, 0.5), (1_600, 0.5)] {
            let input = Self.frame(detector) { amplitude * sin(2 * Double.pi * f * $0) }
            let result = try detector.analyze(input)
            #expect(result.frequencyHz == nil)
            #expect(result.confidence == 0)
            #expect(result.rms.isFinite)
        }
        #expect(try detector.analyze(valid) == baseline)
    }
}
