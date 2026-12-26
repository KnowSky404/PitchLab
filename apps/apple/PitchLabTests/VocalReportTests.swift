import Foundation
import Testing
@testable import PitchLab

struct VocalReportTests {
    private func row(control: Bool = false, date: Double = 0, id: UUID = UUID()) throws -> VocalSummary {
        let controlTrial: [String: Any] = [
            "outcome": "success", "coverage": 0.75, "changeCents": -110,
            "sdCents": 37, "consistency": 0.9, "replayed": false
        ]
        let matching: [String: Any] = [
            "outcome": "success", "coverage": 0.86, "targetHz": 220,
            "meanAbsoluteCents": 10, "sdCents": 5, "finalCents": -3,
            "longestMs": 1500, "replayed": false
        ]
        let miss: [String: Any] = [
            "outcome": "failure", "coverage": 0.7, "targetHz": 330,
            "meanAbsoluteCents": 80, "sdCents": 6, "longestMs": 0, "replayed": false
        ]
        let quiet: [String: Any] = [
            "outcome": "unmeasurable", "coverage": 0, "targetHz": 440, "longestMs": 0, "replayed": false
        ]
        var source: [String: Any] = [
            "id": id.uuidString, "date": date, "mode": control ? "control" : "unassisted",
            "trials": control ? [controlTrial] : [matching, miss, quiet]
        ]
        if control { source["motion"] = "down" }
        else { source["tolerance"] = 25; source["holdMs"] = 1000 }
        return try JSONDecoder().decode(VocalSummary.self, from: JSONSerialization.data(withJSONObject: source))
    }

    @Test func sharedHistoryFiltersRequireTheRightModulePolicyAndKnownDifficulty() throws {
        let control = try row(control: true), matching = try row()
        let calendar = Calendar.current
        let motion = HistorySelection(exercise: .control, status: .completed, feedback: .guided,
                                      difficulty: .motion(.down))
        #expect(motion.matches(control, in: calendar))
        #expect(!motion.matches(matching, in: calendar))
        let cents = HistorySelection(mode: .assessment, feedback: .unassisted, difficulty: .cents(25))
        #expect(cents.matches(matching, in: calendar))
        #expect(!cents.matches(control, in: calendar))
        #expect(!cents.matches(mode: .assessment, level: 25, date: matching.date, in: calendar))
        #expect(!HistorySelection(status: .invalid).matches(matching, in: calendar))
        #expect(!HistorySelection(source: .webExchange).matches(matching, in: calendar))
        #expect(!HistorySelection(from: matching.date.addingTimeInterval(86400)).matches(matching, in: calendar))
    }

    @Test func filterByLocalDayAndExercise() throws {
        let first = try row(control: true, date: 30_000)
        let second = try row(date: 90_000)
        let all = [first, second]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 8 * 3600))
        var filter = VocalSelection()
        #expect(filter.rows(all, calendar: calendar) == [second, first])
        filter = VocalSelection(module: .control, motion: .down, feedback: .guided)
        #expect(filter.rows(all, calendar: calendar) == [first])
        filter = VocalSelection(module: .matching, feedback: .unassisted, tolerance: .twentyFive, hold: .oneSecond)
        #expect(filter.rows(all, calendar: calendar) == [second])
        filter.hold = .twoSeconds
        #expect(filter.rows(all, calendar: calendar).isEmpty)
        filter = VocalSelection(from: Date(timeIntervalSinceReferenceDate: 61_000), through: second.date)
        #expect(filter.rows(all, calendar: calendar) == [second])
        filter.through = first.date
        #expect(filter.dates.isInvalid(in: calendar))
        #expect(filter.rows(all, calendar: calendar).isEmpty)
    }

    private func quietMatch(_ mode: VocalSummary.Mode, date: Double) throws -> VocalSummary {
        let trial: [String: Any] = [
            "outcome": "unmeasurable", "coverage": 0, "targetHz": 440, "longestMs": 0, "replayed": false
        ]
        let values: [String: Any] = [
            "id": UUID().uuidString, "date": date, "mode": mode.rawValue, "tolerance": 25, "holdMs": 1000,
            "trials": Array(repeating: trial, count: mode == .unassisted ? 3 : 1)
        ]
        return try JSONDecoder().decode(VocalSummary.self, from: JSONSerialization.data(withJSONObject: values))
    }

    @Test func measurableTrialFilterPreservesWholeSessions() throws {
        let full = try row(control: true)
        let mixed = try row(date: 100)
        let quiet = try quietMatch(.unassisted, date: 200)
        let all = [full, mixed, quiet]
        var filter = VocalSelection(measurability: .all)
        #expect(filter.rows(all, calendar: .current) == [full])
        filter.measurability = .partial
        let selection = filter.rows(all, calendar: .current)
        #expect(selection == [mixed])
        #expect(mixed.measurable == 2 && mixed.successRate == 0.5)
        let report = try VocalReport(selection)
        #expect(report.sessions.first?.trials.count == 3)
        let json = String(decoding: try report.data(.json), as: UTF8.self)
        let sessions = String(decoding: try report.data(.sessions), as: UTF8.self)
        let trials = String(decoding: try report.data(.trials), as: UTF8.self)
        let markdown = String(decoding: try report.data(.markdown), as: UTF8.self)
        #expect(json.contains("unmeasurable") && !json.contains("control"))
        #expect(sessions.contains(#""3","1","2","0.5""#))
        #expect(trials.contains("failure") && trials.contains("unmeasurable"))
        #expect(markdown.contains("Successful / measurable / total: 1 / 2 / 3"))
        filter.mode = .practice
        #expect(filter.rows(all, calendar: .current).isEmpty)
        filter.mode = .assessment
        filter.measurability = .unmeasurable
        #expect(filter.rows(all, calendar: .current) == [quiet])
        #expect(quiet.successRate == nil)
        filter.measurability = nil
        #expect(filter.rows(all, calendar: .current) == [quiet, mixed])
    }

    @Test func trainingModeIsIndependentOfFeedbackAndMeasurability() throws {
        let control = try row(control: true, date: 0)
        let guided = try quietMatch(.guided, date: 10)
        let delayed = try quietMatch(.delayed, date: 86_400)
        let assessment = try quietMatch(.unassisted, date: 86_401)
        let all = [delayed, control, assessment, guided]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        var filter = VocalSelection(mode: .practice)
        let practice = filter.rows(all, calendar: calendar)
        #expect(practice == [delayed, guided, control])
        filter.module = .matching
        filter.tolerance = .twentyFive
        filter.hold = .oneSecond
        #expect(filter.rows(all, calendar: calendar) == [delayed, guided])
        filter.from = delayed.date
        #expect(filter.rows(all, calendar: calendar) == [delayed])
        filter.feedback = .unassisted
        #expect(filter.rows(all, calendar: calendar).isEmpty)
        filter.mode = .assessment
        let assessed = filter.rows(all, calendar: calendar)
        #expect(assessed == [assessment])
        #expect(assessment.successRate == nil)
        filter = VocalSelection(module: .control, mode: .assessment)
        #expect(filter.rows(all, calendar: calendar).isEmpty)
        #expect(VocalSelection().rows(all, calendar: calendar) == [assessment, delayed, guided, control])

        let practiceReport = try VocalReport(practice)
        let assessmentReport = try VocalReport(assessed)
        #expect(practiceReport.sessions.map(\.feedback) == ["delayed", "guided", "guided"])
        #expect(practiceReport.sessions.map(\.mode) == ["practice", "practice", "practice"])
        #expect(assessmentReport.sessions.map(\.mode) == ["assessment"])
        for format in VocalReport.Format.allCases {
            let training = String(decoding: try practiceReport.data(format), as: UTF8.self)
            let test = String(decoding: try assessmentReport.data(format), as: UTF8.self)
            #expect(training.contains("practice") && training.contains("delayed"))
            #expect(!training.contains("assessment") && !training.contains("unassisted"))
            #expect(test.contains("assessment") && test.contains("unassisted"))
            #expect(!test.contains("practice") && !test.contains("guided"))
        }
    }

    @MainActor @Test func deleteOneFilteredSummaryAndReopen() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = VocalHistory(folder: root)
        let first = try row(control: true)
        let twin = try row(control: true)
        let hidden = try row()
        for item in [first, twin, hidden] { store.save(item) }
        let filter = VocalSelection(module: .control)
        let visible = filter.rows(store.summaries, calendar: .current)
        #expect(visible.count == 2 && visible.contains(first))
        let review = store.revision
        do {
            let lease = try store.beginExport(reviewedAt: review, rows: visible)
            try withExtendedLifetime(lease) { () throws -> Void in
                #expect(!store.delete(first, reviewedAt: review))
                #expect(throws: (any Error).self) {
                    try store.beginExport(reviewedAt: review, rows: [twin])
                }
                let unchanged = try store.verifiedRows()
                #expect(unchanged == [hidden, twin, first])
            }
        }
        #expect(store.delete(first, reviewedAt: review))
        #expect(!store.delete(first, reviewedAt: store.revision))
        #expect(!store.delete(twin, reviewedAt: review))
        #expect(throws: (any Error).self) {
            try store.beginExport(reviewedAt: review, rows: [twin])
        }
        let reopened = VocalHistory(folder: root)
        #expect(try reopened.verifiedRows() == [hidden, twin])
        #expect(filter.rows(reopened.summaries, calendar: .current) == [twin])
        #expect(VocalSelection(mode: .assessment).rows(reopened.summaries, calendar: .current) == [hidden])
        #expect(try VocalReport(reopened.summaries).sessions.count == 2)
        let stale = reopened.revision
        reopened.save(try row(control: true, date: 10))
        #expect(!reopened.delete(twin, reviewedAt: stale))
        #expect(try reopened.verifiedRows().suffix(2) == [hidden, twin])
        #expect(!reopened.summaries.contains(first))
    }

    @MainActor @Test func exportProtectsOldestAtCapacityUntilExplicitSaveRetry() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "vocal-summaries-v1.json")
        func session(_ number: Int) throws -> VocalSummary {
            let suffix = String(format: "%012d", Int32(number))
            let id = try #require(UUID(uuidString: "AAAAAAAA-AAAA-4AAA-8AAA-" + suffix))
            return try row(control: true, date: Double(number), id: id)
        }
        let full = try (1...50).reversed().map { try session($0) }
        let oldest = try #require(full.last)
        let next = try session(51)
        let original = try JSONEncoder().encode(full)
        try original.write(to: file)
        let store = VocalHistory(folder: root)
        let revision = store.revision
        do {
            let lease = try store.beginExport(reviewedAt: revision, rows: [oldest])
            withExtendedLifetime(lease) {
                #expect(!store.save(next))
                #expect(!store.failed)
                #expect(store.revision == revision)
            }
        }
        #expect(try store.verifiedRows() == full)
        #expect(try Data(contentsOf: file) == original)
        #expect(store.save(next))
        #expect(store.revision != revision)
        let reopened = VocalHistory(folder: root)
        #expect(try reopened.verifiedRows() == [next] + Array(full.dropLast()))
    }

    @MainActor @Test func changedUnfilteredSourceBlocksDeletionWithoutReplacingIt() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = VocalHistory(folder: root)
        let selected = try row(control: true)
        store.save(selected)
        let revision = store.revision
        let file = root.appending(path: "vocal-summaries-v1.json")
        let original = try Data(contentsOf: file)
        #expect(store.visibleSummaries == [selected])
        // An equivalent decoded file is still a different source.
        try (original + Data([10])).write(to: file, options: .atomic)
        #expect(throws: (any Error).self) { try store.verifiedRows() }
        let writer = VocalHistory(folder: root)
        let hidden = try row()
        writer.save(hidden)
        let replacement = try Data(contentsOf: file)
        #expect(!store.delete(selected, reviewedAt: revision))
        #expect(store.failed && store.summaries == [selected])
        #expect(store.visibleSummaries.isEmpty)
        #expect(try Data(contentsOf: file) == replacement)
        #expect(try VocalHistory(folder: root).verifiedRows() == [hidden, selected])
    }

    @MainActor @Test func deletionCannotStripUnknownFieldsFromAnotherSummary() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let selected = try row(control: true)
        let bytes = try JSONEncoder().encode([selected, row()])
        var rows = try #require(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        rows[1]["futureField"] = 7
        let original = try JSONSerialization.data(withJSONObject: rows)
        let file = root.appending(path: "vocal-summaries-v1.json")
        try original.write(to: file)
        let store = VocalHistory(folder: root)
        #expect(store.summaries.count == 2)
        #expect(!store.delete(selected, reviewedAt: store.revision))
        #expect(store.failed)
        #expect(try Data(contentsOf: file) == original)
    }

    @Test func reportsReflectOnlySelectedTrials() throws {
        let first = try row(control: true)
        let second = try row(date: 86_400)
        let report = try VocalReport([second, first])
        let json = try report.data(.json)
        let document = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
        #expect(document["format"] as? String == "pitchlab-apple-vocal-report")
        let sessions = try #require(document["sessions"] as? [[String: Any]])
        #expect(sessions.count == 2)
        #expect(sessions[0]["completedAtUTC"] as? String == "2001-01-02T00:00:00.000Z")
        #expect(sessions[0]["successRate"] as? Double == 0.5)
        #expect(sessions[0]["measurable"] as? Int == 2)
        #expect(sessions[0]["mode"] as? String == "assessment")
        #expect(sessions[1]["mode"] as? String == "practice")
        for format in VocalReport.Format.allCases {
            let text = String(decoding: try report.data(format), as: UTF8.self)
            #expect(!text.contains(first.id.uuidString))
            #expect(!text.contains(second.id.uuidString))
            #expect(!text.contains("trace"))
        }
        let sessionCSV = String(decoding: try report.data(.sessions), as: UTF8.self)
        #expect(sessionCSV.components(separatedBy: "\r\n").count == 4)
        let trials = String(decoding: try report.data(.trials), as: UTF8.self)
        let lines = trials.components(separatedBy: "\r\n")
        #expect(lines.count == 6)
        #expect(lines[1].hasPrefix("\"1\","))
        #expect(lines[4].hasPrefix("\"2\","))
        #expect(lines[4].contains("\"-110.0\""))
        #expect(!lines[4].contains("false"))
        #expect(lines[3].contains("\"unmeasurable\""))
        let md = String(decoding: try report.data(.markdown), as: UTF8.self)
        #expect(md.contains("10.0 / 80.0 / 80.0 (n=2)"))
        #expect(md.contains("0.0 / 70.0 / 86.0 (n=3)"))
        #expect(md.contains("1 / 2 / 3"))
        let single = String(decoding: try VocalReport([first]).data(.json), as: UTF8.self)
        #expect(!single.contains("assessment"))
        #expect(!single.contains("targetHz"))
    }

    @Test func rejectUnusableSelectionAndContradictoryControl() throws {
        let first = try row()
        #expect(throws: VocalReport.Failure.invalidSelection) { try VocalReport([]) }
        #expect(throws: VocalReport.Failure.invalidSelection) { try VocalReport([first, first]) }
        var trial = try #require(row(control: true).trials.first)
        #expect(!trial.fits(.up))
        #expect(trial.fits(.down))
        trial.consistency = 0.6
        #expect(!trial.fits(.down))
    }
}
