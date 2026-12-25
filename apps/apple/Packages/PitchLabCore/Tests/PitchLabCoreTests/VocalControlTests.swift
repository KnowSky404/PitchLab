import Foundation
import PitchLabCore
import Testing

private struct ControlVectors: Decodable {
    struct Case: Decodable {
        struct Expected: Decodable {
            let frames: Int
            let validMs, coverage: Double
            let sdCents, startHz, changeCents, turnCents, consistency: Double?
            let directionCorrect: Bool?
            let outcome: String
        }

        let name, motion: String
        let centsByBin: [Double?]
        let hopMs: Int
        let skip: [Int]
        let expected: Expected
    }

    let version: Int
    let referenceHz, absoluteTolerance: Double
    let cases: [Case]

    static func load() throws -> Self {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let file = directory.appendingPathComponent("../../../../../../shared/test-vectors/vocal-control-v1.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }
}

struct VocalControlTests {
    @Test func allV1MetricsMatchSharedWebVectors() throws {
        let vectors = try ControlVectors.load()
        #expect(vectors.version == 1)
        for vector in vectors.cases {
            let motion = try #require(VocalControl.Motion(rawValue: vector.motion))
            let input = try stride(from: 0, to: 5_000, by: vector.hopMs).enumerated().compactMap {
                (index, ms) -> VocalResponseTrace.Observation? in
                guard !vector.skip.contains(index) else { return nil }
                let cents = vector.centsByBin[ms / 500]
                return VocalResponseTrace.Observation(
                    elapsedMs: Double(ms),
                    frequencyHz: try cents.map { try Pitch.transpose(vectors.referenceHz, byCents: $0) }
                )
            }
            let result = try VocalControl.evaluate(VocalResponseTrace(input), motion: motion)
            let expected = vector.expected
            #expect(result.outcome.rawValue == expected.outcome, "\(vector.name)")
            #expect(result.frames == expected.frames, "\(vector.name)")
            #expect(result.directionCorrect == expected.directionCorrect, "\(vector.name)")
            let scalars: [(String, Double?, Double?)] = [
                ("validMs", result.validMs, expected.validMs),
                ("coverage", result.coverage, expected.coverage),
                ("sdCents", result.sdCents, expected.sdCents),
                ("startHz", result.startHz, expected.startHz),
                ("changeCents", result.changeCents, expected.changeCents),
                ("turnCents", result.turnCents, expected.turnCents),
                ("consistency", result.consistency, expected.consistency),
            ]
            for (field, swift, web) in scalars {
                if let swift, let web {
                    #expect(abs(swift - web) <= vectors.absoluteTolerance, "\(vector.name): \(field)")
                } else {
                    #expect(swift == web, "\(vector.name): \(field)")
                }
            }
        }
    }

    @Test func invalidTracesAreNotClassifiedAsTrainingMisses() throws {
        typealias Observation = VocalResponseTrace.Observation
        for time in [-1, .nan, .infinity, 5_000] {
            #expect(throws: VocalResponseTrace.ValidationError.invalidTimestamp) {
                try VocalResponseTrace([Observation(elapsedMs: time, frequencyHz: 440)])
            }
        }
        for hz in [0, .nan, .infinity, 59, 1051] {
            #expect(throws: VocalResponseTrace.ValidationError.invalidFrequency) {
                try VocalResponseTrace([Observation(elapsedMs: 0, frequencyHz: hz)])
            }
        }
        for time in [0.0, 19.0, 20.0] {
            #expect(throws: VocalResponseTrace.ValidationError.invalidTimestamp) {
                try VocalResponseTrace([20, time].map { Observation(elapsedMs: $0, frequencyHz: nil) })
            }
        }
        let tooMany = (0..<127).map { Observation(elapsedMs: Double($0), frequencyHz: 440) }
        #expect(throws: VocalResponseTrace.ValidationError.tooManyObservations) {
            try VocalResponseTrace(tooMany)
        }
        let missing = try VocalControl.evaluate(VocalResponseTrace([]), motion: .steady)
        #expect(missing.outcome == .unmeasurable)
        #expect(missing.sdCents == nil)
        #expect(missing.directionCorrect == nil)
    }
}
