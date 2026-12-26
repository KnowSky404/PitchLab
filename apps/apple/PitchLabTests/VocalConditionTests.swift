import Foundation
import Testing
@testable import PitchLab

@MainActor
struct VocalConditionTests {
    private let conditions = VocalConditions(device: "Demo", system: "Fixture", output: "Headset",
        microphone: "Built-in", volume: "30%", noise: "Quiet", notes: "Test é")

    private func row(_ date: Int, mode: String = "guided", rate: Int = 44_100, replay: Bool = false,
                     target: Int = 220, volume: Double = 0.4, setup: Bool = true,
                     hold: Int = 1000, tolerance: Int = 25, conditions: VocalConditions? = nil) throws -> VocalSummary {
        let scored: [String: Any] = ["outcome": "success", "coverage": 0.9, "sdCents": 2, "replayed": replay,
            "targetHz": target, "finalCents": -3, "meanAbsoluteCents": 4, "longestMs": 2100]
        let missed: [String: Any] = ["outcome": "failure", "coverage": 0.8, "sdCents": 5, "replayed": false,
            "targetHz": 220, "meanAbsoluteCents": 10, "longestMs": 0]
        let missing: [String: Any] = ["outcome": "unmeasurable", "coverage": 0.1, "sdCents": 51,
            "replayed": false, "targetHz": 220, "meanAbsoluteCents": 81, "longestMs": 0]
        let trials = mode == "unassisted" ? [scored, missed, missing] : [mode == "delayed" ? missing : scored]
        var object: [String: Any] = ["id": UUID().uuidString, "date": date, "mode": mode,
            "tolerance": tolerance, "holdMs": hold, "trials": trials]
        if setup {
            object["setupEvidence"] = ["version": 1, "source": "list", "targets": [220, 221],
                "lowHz": 200, "highHz": 230, "appVolume": volume, "inputRates": Array(repeating: rate, count: trials.count)] as [String: Any]
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        let base = try JSONDecoder().decode(VocalSummary.self, from: data)
        #expect(base.valid && base.localConditions == nil)
        return try #require(base.includingConditions(conditions ?? self.conditions))
    }

    @Test func boundedOptionalDescriptionsAreExact() throws {
        #expect(!VocalConditions().valid)
        #expect(VocalConditions(notes: "personal").reusable == nil)
        #expect(conditions.reusable?.notes == "" && conditions.reusable?.device == "Demo")
        #expect(conditions != VocalConditions(device: "Demo", system: "Fixture", output: "Headset",
            microphone: "Built-in", volume: "30%", noise: "Quiet", notes: "Test e\u{301}"))
        #expect(VocalConditions(device: String(repeating: "😀", count: 75)).valid)
        for bad in [" ", "\u{200B}", "fake\nlabel", "a\u{202E}b", String(repeating: "😀", count: 76)] {
            #expect(!VocalConditions(device: bad).valid)
        }
        #expect(!VocalConditions(version: 2, device: "Demo").valid)
        let partial = try row(1, setup: false, conditions: VocalConditions(notes: "Partial"))
        #expect(partial.valid && partial.localConditions?.complete == false)
    }

    @Test func privateRoundTripAndNoReportDisclosure() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = VocalHistory(folder: folder)
        let item = try row(3)
        #expect(history.save(item))
        for format in VocalReport.Format.allCases {
            let redacted = try VocalReport([item.withoutPrivateDetails]).data(format)
            #expect(try VocalReport([item]).data(format) == redacted)
        }
        let reopened = VocalHistory(folder: folder)
        #expect(try reopened.verifiedRows() == [item])
        #expect(reopened.delete(item, reviewedAt: reopened.revision))
        #expect(VocalHistory(folder: folder).visibleSummaries.isEmpty)
        #expect(throws: (any Error).self) { try history.verifiedRows() }
        #expect(history.visibleSummaries.isEmpty)
    }

    @Test func compareOnlyVerifiedSameConditions() throws {
        let selected = try row(8)
        let history = try (1...9).map { try row($0) }
        var other = conditions
        other.notes = "Test e\u{301}"
        let variants = try [row(1, rate: 48_000), row(1, replay: true), row(1, target: 221),
            row(1, volume: 0.41), row(1, setup: false), row(1, hold: 500), row(1, tolerance: 10),
            row(1, conditions: other), row(1, mode: "delayed"), row(1, mode: "unassisted")]
        #expect(VocalComparison.points(through: selected, in: variants + [selected]).isEmpty)
        #expect(VocalComparison.points(through: selected, in: history).isEmpty)
        #expect(VocalComparison.points(through: selected, in: history + [selected, selected]).isEmpty)
        let points = VocalComparison.points(through: selected, in: history.reversed() + [selected])
        #expect(points.map(\.date) == history[3...7].map(\.date))
        let partial = VocalConditions(noise: "Quiet")
        let a = try row(1, conditions: partial)
        let b = try row(2, conditions: partial)
        #expect(VocalComparison.points(through: b, in: [a, b]).isEmpty)
    }

    @Test func preserveMissingAndDifferentDenominators() throws {
        let a = try row(1, mode: "unassisted")
        let b = try row(2, mode: "unassisted")
        let point = try #require(VocalComparison.points(through: b, in: [a, b]).last)
        #expect(point.successful == 1 && point.measurable == 2 && point.responses == 3)
        #expect(abs(point.coverage - 0.6) < 1e-10)
        #expect(point.deviations == [2, 5] && point.errors == [4, 10])
        let silent = try VocalComparison.Point(row(3, mode: "delayed"))
        #expect(silent.measurable == 0 && silent.deviations.isEmpty && silent.errors.isEmpty)
    }
}
