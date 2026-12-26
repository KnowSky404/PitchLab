import Foundation
import Testing
@testable import PitchLab

@MainActor
struct VocalConditionTests {
    private let conditions = VocalConditions(device: "Demo", system: "Fixture", output: "Headset",
        microphone: "Built-in", volume: "30%", noise: "Quiet", notes: "Test é")

    private func row(_ date: Int, mode: String = "guided", rate: Int = 44_100, replay: Bool = false,
                     target: Int = 220, volume: Double = 0.4, setup: Bool = true,
                     hold: Int = 1000, tolerance: Int = 25, conditions: VocalConditions? = nil,
                     rates: [Int]? = nil, targets: [Int] = [220, 221]) throws -> VocalSummary {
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
            object["setupEvidence"] = ["version": 1, "source": "list", "targets": targets,
                "lowHz": 200, "highHz": 230, "appVolume": volume, "inputRates": rates ?? Array(repeating: rate, count: trials.count)] as [String: Any]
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

    private func performance(_ rows: [VocalSummary], selection: VocalSelection = .init()) throws -> VocalPerformance {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = VocalHistory(folder: folder)
        for item in rows { try #require(history.save(item)) }
        let reopened = VocalHistory(folder: folder)
        return try reopened.performance(selection: selection, calendar: .current, revision: reopened.revision)
    }

    @Test func homeUsesOnlyThreeLatestEligibleGroupsAndFiveRecentPoints() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = VocalHistory(folder: folder)
        let empty = try VocalOverview(history: history, revision: history.revision)
        #expect(empty.groups.isEmpty)
        let series = try (1...7).map { try row($0) }
        let assessment = try row(8, mode: "unassisted")
        let delayed = try row(9, mode: "delayed")
        let all = try series + [row(0, replay: true), assessment, delayed, row(10, setup: false),
            row(11, conditions: .init(noise: "x")), row(12, mode: "unassisted", rates: [44100, 48000, 44100])]
        // Reverse insertion order to make file order differ from completion order.
        for item in all.reversed() { try #require(history.save(item)) }
        let rev = history.revision
        let data = try VocalOverview(history: history, revision: rev)
        #expect(data.missingSetup == 1 && data.missingConditions == 1 && data.mixedRates == 1)
        #expect(data.groups.map(\.mode) == [.delayed, .unassisted, .guided])
        #expect(data.groups.map(\.sessions) == [1, 1, 7])
        try #require(data.groups.count == 3)
        #expect(data.groups[2].points.map(\.date) == series.suffix(5).map(\.date))
        let missing = try #require(data.groups[0].points.first)
        #expect(missing.measurable == 0 && missing.errors.isEmpty && missing.deviations.isEmpty)
        let point = try #require(data.groups[1].points.first)
        #expect(point.responses == 3 && point.measurable == 2 && point.successful == 1)
        #expect(abs(point.coverage - 0.6) < 1e-10 && point.errors == [4, 10])
        #expect(point.initialErrors.isEmpty && point.qualificationTimes.isEmpty)
        let display = String(reflecting: data)
        for secret in [conditions.device, conditions.noise, conditions.notes, "targetHz", "traceEvidence",
                       assessment.id.uuidString, "VocalPerformance.Pair"] {
            #expect(!display.contains(secret))
        }
        try #require(history.delete(delayed, reviewedAt: rev))
        #expect(throws: ManualError.conflict) { try VocalOverview(history: history, revision: rev) }
        let refreshed = try VocalOverview(history: history, revision: history.revision)
        #expect(refreshed.groups.last?.replayed == true)
        try FileManager.default.removeItem(at: folder.appending(path: "vocal-summaries-v1.json"))
        #expect(throws: (any Error).self) { try VocalOverview(history: history, revision: history.revision) }
        #expect(history.failed && history.visibleSummaries.isEmpty)
    }

    @Test func pairsUseAllMatchingDrawsAndTrendsUseOnlyFiveRecentSessions() throws {
        var rows = try (1...7).map { try row($0) }
        rows += try [row(8, target: 221), row(9, mode: "unassisted", target: 221),
                     row(10, mode: "delayed"), row(11, replay: true)]
        let result = try performance(rows)
        #expect(result.gap == nil && result.selected == 11)
        try #require(result.pairs.count == 2)
        let first = result.pairs[0], second = result.pairs[1]
        #expect(first.guided.measurable == 1 && first.guided.successes == 1)
        #expect(first.unassisted.measurable == 1 && first.unassisted.successes == 1)
        #expect(second.guided.measurable == 7 && second.guided.successes == 7)
        #expect(second.unassisted.measurable == 1 && second.unassisted.successes == 0)
        #expect(result.trends.count == 4)
        let guided = try #require(result.trends.first { $0.mode == .guided && !$0.replayed })
        #expect(guided.sessions == 8 && guided.points.map(\.date) == rows[3...7].map(\.date))
        let assessment = try #require(result.trends.first { $0.mode == .unassisted }?.points.first)
        #expect(assessment.responses == 3 && assessment.measurable == 2 && assessment.successful == 1)
        #expect(assessment.errors == [4, 10] && assessment.initialErrors.isEmpty && assessment.qualificationTimes.isEmpty)
        #expect(abs(assessment.coverage - 0.6) < 1e-10)
        #expect(!String(reflecting: result).contains(conditions.notes))
        #expect(!String(reflecting: result).contains("targetHz"))
        #expect(!String(reflecting: result).contains(rows[0].id.uuidString))
    }

    @Test func pairsRequireExactEvidenceWithoutReplays() throws {
        let assessment = try row(8, mode: "unassisted")
        var other = conditions
        other.notes = "Test e\u{301}"
        for item in try [row(1, target: 221), row(1, rate: 48_000), row(1, volume: 0.41),
                         row(1, hold: 500), row(1, tolerance: 10), row(1, conditions: other),
                         row(1, targets: [221, 220])] {
            let projected = try performance([item, assessment])
            #expect(projected.pairs.isEmpty && projected.gap == .differentConditions)
        }
        #expect(try performance([row(2, replay: true), assessment]).gap == .noEligibleTrials)
        #expect(try performance([row(2, mode: "delayed"), assessment]).gap == .onePolicy)
        #expect(try performance([row(2, mode: "delayed")]).gap == .onePolicy)
        let partial = try performance([row(1, setup: false), row(2, conditions: .init(noise: "x")),
                                       row(3, mode: "unassisted", rates: [44_100, 48_000, 44_100])])
        #expect(partial.missingSetup == 1 && partial.missingConditions == 1 && partial.mixedRates == 1)
        #expect(partial.trends.isEmpty && partial.gap == .missingEvidence)
    }

    @Test func filtersNeverAddCounterpartsOrMixControlMotions() throws {
        let rows = try [row(1), row(2, mode: "unassisted")]
        #expect(try performance([], selection: .init()).gap == .empty)
        #expect(try performance(rows, selection: .init(feedback: .guided)).gap == .onePolicy)
        #expect(try performance(rows, selection: .init(mode: .assessment)).gap == .onePolicy)
        #expect(try performance(rows, selection: .init(measurability: .partial)).selected == 1)
        #expect(try performance(rows, selection: .init(tolerance: .ten)).gap == .empty)
        #expect(try performance(rows, selection: .init(from: .distantFuture)).gap == .empty)
        #expect(throws: (any Error).self) {
            try performance(rows, selection: .init(from: .now, through: .distantPast))
        }
        var controls: [VocalSummary] = []
        for (index, motion) in ["up", "down", "up"].enumerated() {
            let json = """
            {"id":"\(UUID().uuidString)","date":\(index),"mode":"control","motion":"\(motion)",
             "trials":[{"outcome":"unmeasurable","coverage":0,"replayed":false}],
             "setupEvidence":{"version":1,"source":"control","targets":[],"appVolume":0.4,"inputRates":[44100]}}
            """
            let value = try JSONDecoder().decode(VocalSummary.self, from: Data(json.utf8))
            controls.append(try #require(value.includingConditions(conditions)))
        }
        let all = try performance(controls + rows, selection: .init(module: .control))
        #expect(all.trends.map(\.sessions) == [2, 1] && all.gap == .noMatching)
        #expect(all.trends[0].points.allSatisfy { $0.measurable == 0 && $0.directions.isEmpty })
    }

    @Test func comparisonRequiresCurrentRevisionAndCompleteKnownSource() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let history = VocalHistory(folder: folder)
        let guided = try row(1), test = try row(2, mode: "unassisted")
        try #require(history.save(guided))
        let old = history.revision
        try #require(history.save(test))
        #expect(throws: ManualError.conflict) {
            try history.performance(selection: .init(), calendar: .current, revision: old)
        }
        let file = folder.appending(path: "vocal-summaries-v1.json")
        let original = try Data(contentsOf: file)
        let revision = history.revision
        let result = try history.performance(selection: .init(), calendar: .current, revision: revision)
        #expect(result.pairs.count == 1 && history.revision == revision)
        #expect(try Data(contentsOf: file) == original)
        try #require(history.delete(test, reviewedAt: revision))
        #expect(try history.performance(selection: .init(), calendar: .current, revision: history.revision).pairs.isEmpty)
        var unknown = try #require(JSONSerialization.jsonObject(with: original) as? [[String: Any]])
        unknown[0]["newProtocol"] = 2
        let bytes = try JSONSerialization.data(withJSONObject: unknown)
        try bytes.write(to: file, options: .atomic)
        #expect(throws: (any Error).self) {
            try history.performance(selection: .init(feedback: .guided), calendar: .current, revision: history.revision)
        }
        #expect(history.failed && history.visibleSummaries.isEmpty)
        let newer = VocalHistory(folder: folder)
        #expect(throws: (any Error).self) {
            try newer.performance(selection: .init(feedback: .guided), calendar: .current, revision: newer.revision)
        }
        #expect(try Data(contentsOf: file) == bytes)
        try JSONEncoder().encode([guided, guided]).write(to: file)
        let duplicate = VocalHistory(folder: folder)
        #expect(duplicate.failed)
        #expect(throws: (any Error).self) {
            try duplicate.performance(selection: .init(), calendar: .current, revision: duplicate.revision)
        }
    }
}
