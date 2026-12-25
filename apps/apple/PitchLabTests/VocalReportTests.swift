import Foundation
import Testing
@testable import PitchLab

struct VocalReportTests {
    private func row(control: Bool = false, date: Double = 0) throws -> VocalSummary {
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
            "id": UUID().uuidString, "date": date, "mode": control ? "control" : "unassisted",
            "trials": control ? [controlTrial] : [matching, miss, quiet]
        ]
        if control { source["motion"] = "down" }
        else { source["tolerance"] = 25; source["holdMs"] = 1000 }
        return try JSONDecoder().decode(VocalSummary.self, from: JSONSerialization.data(withJSONObject: source))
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
