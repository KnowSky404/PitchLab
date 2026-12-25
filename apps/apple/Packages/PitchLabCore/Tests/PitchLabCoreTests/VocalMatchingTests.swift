import Foundation
import PitchLabCore
import Testing

private struct MatchingVectors: Decodable {
    struct Case: Decodable {
        struct Run: Decodable {
            let frames: Int
            let `repeat`: [Double?]
        }

        struct Expected: Decodable {
            let frames: Int
            let validMs, coverage, longestMs: Double
            let sdCents, initialCents, finalCents, initialAbsCents, finalAbsCents: Double?
            let maeCents, medianAbsCents, rmseCents, inTuneFraction: Double?
            let entryMs, qualifiedMs, reductionCents: Double?
            let outcome: String
            let correction: String?
            let corrected: Bool
        }

        let name: String
        let targetHz: Double
        let tolerance, holdMs, hopMs: Int
        let skip: [Int]
        let runs: [Run]
        let expected: Expected
    }

    let version: Int
    let absoluteTolerance: Double
    let cases: [Case]

    static func load() throws -> Self {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let file = directory.appendingPathComponent("../../../../../../shared/test-vectors/vocal-matching-v1.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }
}

struct VocalMatchingTests {
    @Test func webLegacyReproductionDoesNotChangeLiveScoring() throws {
        // Independent Web regression from tests/vocal-compat.test.ts.
        let trace = try VocalResponseTrace((0..<125).map { index in
            let hz = index.isMultiple(of: 2) ? 434.31853533627884 : 445.75578578542996
            return .init(elapsedMs: Double(index * 40), frequencyHz: hz)
        })
        let current = try VocalMatching.evaluate(trace, targetHz: 440, tolerance: .twentyFive, hold: .oneSecond)
        let old = try VocalMatching.evaluateLegacyWebImport(trace, targetHz: 440, tolerance: .twentyFive, hold: .oneSecond)
        #expect(current.outcome == .success && current.longestMs == 5000)
        #expect(old.outcome == .failure && old.longestMs == 40)
        #expect(old.qualifiedMs == nil && old.initialCents == nil)
    }

    @Test func allV1MetricsMatchSharedWebVectors() throws {
        let vectors = try MatchingVectors.load()
        #expect(vectors.version == 1)
        for vector in vectors.cases {
            let tolerance = try #require(VocalMatching.Tolerance(rawValue: vector.tolerance))
            let hold = try #require(VocalMatching.Hold(rawValue: vector.holdMs))
            let offsets: [Double?] = vector.runs.flatMap { run in
                (0..<run.frames).map { run.repeat[$0 % run.repeat.count] }
            }
            let input = try offsets.enumerated().compactMap {
                (index, cents) -> VocalResponseTrace.Observation? in
                let ms = index * vector.hopMs
                guard ms < 5_000, !vector.skip.contains(index) else { return nil }
                return VocalResponseTrace.Observation(
                    elapsedMs: Double(ms),
                    frequencyHz: try cents.map { try Pitch.transpose(vector.targetHz, byCents: $0) }
                )
            }
            let result = try VocalMatching.evaluate(
                VocalResponseTrace(input), targetHz: vector.targetHz, tolerance: tolerance, hold: hold
            )
            let expected = vector.expected
            #expect(result.frames == expected.frames, "\(vector.name)")
            #expect(result.outcome.rawValue == expected.outcome, "\(vector.name)")
            #expect(result.correction?.rawValue == expected.correction, "\(vector.name)")
            #expect(result.corrected == expected.corrected, "\(vector.name)")
            let scalars: [(String, Double?, Double?)] = [
                ("validMs", result.validMs, expected.validMs),
                ("coverage", result.coverage, expected.coverage),
                ("sdCents", result.sdCents, expected.sdCents),
                ("initialCents", result.initialCents, expected.initialCents),
                ("finalCents", result.finalCents, expected.finalCents),
                ("initialAbsCents", result.initialAbsCents, expected.initialAbsCents),
                ("finalAbsCents", result.finalAbsCents, expected.finalAbsCents),
                ("maeCents", result.maeCents, expected.maeCents),
                ("medianAbsCents", result.medianAbsCents, expected.medianAbsCents),
                ("rmseCents", result.rmseCents, expected.rmseCents),
                ("inTuneFraction", result.inTuneFraction, expected.inTuneFraction),
                ("longestMs", result.longestMs, expected.longestMs),
                ("entryMs", result.entryMs, expected.entryMs),
                ("qualifiedMs", result.qualifiedMs, expected.qualifiedMs),
                ("reductionCents", result.reductionCents, expected.reductionCents),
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

    @Test func nonfiniteAndOutOfProtocolTargetsAreRejectedBeforeScoring() throws {
        let trace = try VocalResponseTrace([])
        let rejected: [Double] = [64, 1001, .nan, .infinity, -.infinity]
        for invalid in rejected {
            #expect(throws: VocalMatching.ValidationError.invalidTarget) {
                try VocalMatching.evaluate(trace, targetHz: invalid, tolerance: .ten, hold: .halfSecond)
            }
        }
        for limit in [65.0, 1000.0] {
            let result = try VocalMatching.evaluate(trace, targetHz: limit, tolerance: .ten, hold: .halfSecond)
            #expect(result.outcome == .unmeasurable)
            #expect(result.maeCents == nil)
            #expect(result.qualifiedMs == nil)
        }
    }
}
