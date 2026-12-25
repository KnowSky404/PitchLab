import Foundation
import PitchLabCore
import Testing

/// Exercises real detector framing and scoring with generated samples only.
/// The simulated permission transition never calls a system authorization API.
struct VocalPCMScoringTests {
    typealias Observation = VocalResponseTrace.Observation

    private static func run(_ generate: (Int, Double) -> Float) throws -> [Observation] {
        let rate = 16_000.0
        let chunkSizes = [513, 1_029, 777, 2_001]
        // The extra 80 ms forces frames beyond the response cutoff. Those
        // must not enter the trace even if the final callback contains them.
        let sampleCount = Int(rate * 5.08)
        var session = PitchCaptureSession()
        session.setForeground(true)
        let request = session.requestStart()
        let token = try #require(request)
        let granted = session.resolvePermission(token, granted: true)
        let began = try session.begin(token, sampleRate: rate)
        try #require(granted)
        try #require(began)
        var observations: [Observation] = []
        var pastDeadline = false
        var index = 0
        var batch = 0
        while index < sampleCount {
            let end = min(index + chunkSizes[batch % chunkSizes.count], sampleCount)
            let pcm = (index..<end).map { generate($0, rate) }
            for reading in try session.accept(pcm, token: token) {
                let ms = reading.elapsedMilliseconds.rounded(.toNearestOrAwayFromZero)
                guard ms < 5_000 else {
                    pastDeadline = true
                    continue
                }
                #expect(!pastDeadline)
                observations.append(Observation(elapsedMs: ms, frequencyHz: reading.measurement.frequencyHz))
            }
            index = end
            batch += 1
        }
        #expect(pastDeadline, "The fixture must actually generate a frame beyond the deadline")
        #expect(observations.count == 124)
        #expect(observations.first?.elapsedMs == 64)
        #expect(observations.last?.elapsedMs == 4_984)
        session.stop()
        #expect(try session.accept([0, 0], token: token).isEmpty)
        return observations
    }

    @Test func continuousPitchQualifiesThroughDetectorAndResponseCutoff() throws {
        let observations = try Self.run { i, rate in
            Float(0.35 * sin(2 * .pi * 440 * Double(i) / rate))
        }
        let trace = try VocalResponseTrace(observations)
        let result = try VocalMatching.evaluate(trace, targetHz: 440, tolerance: .ten, hold: .oneSecond)
        #expect(result.outcome == .success)
        #expect(result.frames == 124)
        #expect(result.validMs == 4_936, "The initial 64 ms are not voiced time")
        #expect(result.longestMs == 4_936)
        #expect(result.entryMs == 0)
        #expect(result.qualifiedMs == 1_000, "Qualification is relative to valid onset")
        #expect((result.maeCents ?? .infinity) < 1)
    }

    @Test func generatedGlideScoresTheRequestedDirection() throws {
        let observations = try Self.run { i, rate in
            let t = Double(i) / rate
            // Phase derivative rises smoothly from 220 to about 320 Hz.
            return Float(0.35 * sin(2 * .pi * (220 * t + 10 * t * t)))
        }
        let trace = try VocalResponseTrace(observations)
        let up = try VocalControl.evaluate(trace, motion: .up)
        let down = try VocalControl.evaluate(trace, motion: .down)
        #expect(up.outcome == .success)
        #expect(up.directionCorrect == true)
        #expect((up.changeCents ?? 0) > 400)
        #expect(down.outcome == .failure)
        #expect(down.directionCorrect == false)
    }

    @Test func realUnvoicedDetectorFramesCannotBridgeStableHolds() throws {
        let observations = try Self.run { i, rate in
            // 300 ms tone, 140 ms silence. No run can reach a 500 ms hold.
            guard i % 7_040 < 4_800 else { return 0 }
            return Float(0.35 * sin(2 * .pi * 440 * Double(i) / rate))
        }
        #expect(observations.contains { $0.frequencyHz == nil })
        let trace = try VocalResponseTrace(observations)
        let result = try VocalMatching.evaluate(trace, targetHz: 440, tolerance: .ten, hold: .halfSecond)
        #expect(result.coverage >= 0.4)
        #expect(result.outcome == .failure)
        #expect(result.longestMs < 500)
        #expect(result.qualifiedMs == nil)
    }

    @Test func generatedSilenceIsUnmeasurableRatherThanAnIncorrectPitch() throws {
        let observations = try Self.run { _, _ in 0 }
        #expect(observations.allSatisfy { $0.frequencyHz == nil })
        let trace = try VocalResponseTrace(observations)
        let matching = try VocalMatching.evaluate(trace, targetHz: 440, tolerance: .fifty, hold: .oneSecond)
        let control = try VocalControl.evaluate(trace, motion: .steady)
        #expect(matching.validMs == 0)
        #expect(matching.outcome == .unmeasurable)
        #expect(matching.maeCents == nil)
        #expect(control.outcome == .unmeasurable)
        #expect(control.directionCorrect == nil)
    }
}
