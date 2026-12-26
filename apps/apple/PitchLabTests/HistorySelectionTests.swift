import Foundation
import Testing
@testable import PitchLab

struct HistorySelectionTests {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(identifier: "America/Los_Angeles")!
        return value
    }

    @Test func filtersKnownSummaryFieldsWithoutChangingRecords() {
        let now = Date(timeIntervalSince1970: 1_730_000_000)
        let selection = HistorySelection(mode: .assessment, difficulty: .cents(700))
        #expect(selection.isActive)
        #expect(selection.matches(mode: .assessment, level: 700, date: now, in: calendar))
        #expect(!selection.matches(mode: .practice, level: 700, date: now, in: calendar))
        #expect(!selection.matches(mode: .assessment, level: 1200, date: now, in: calendar))
        #expect(HistorySelection().matches(mode: .practice, level: 1200, date: now, in: calendar))
    }

    @Test func provenanceCombinesWithVerifiedModeAndSeparatesImportsFromDeviceExport() {
        let date = Date(timeIntervalSince1970: 1_730_000_000)
        let web = HistorySelection(source: .webExchange, mode: .practice)
        #expect(web.isActive)
        #expect(!web.includes(.native))
        #expect(web.matches(source: .webExchange, mode: .practice, level: 700, date: date, in: calendar))
        #expect(!web.matches(source: .webExchange, mode: .assessment, level: 700, date: date, in: calendar))
        #expect(!web.matches(source: .appleExchange, mode: .practice, level: 700, date: date, in: calendar))
        #expect(!web.matches(mode: .practice, level: 700, date: date, in: calendar))
        #expect(HistorySelection().includes(.appleExchange))
        #expect(HistorySelection(source: .native).includes(.native))
    }

    @Test func webProtocolRequiresVerifiedExchangeProvenance() throws {
        let date = Date(timeIntervalSince1970: 1_730_000_000)
        let progress = try DirectionAttempt(
            line: "\(UUID().uuidString):1730000000:assessment:700:incomplete:3:3:0:19", for: .assessment)
        let voice = try VocalAttempt.parse("\(UUID().uuidString):1730000000:guided:incomplete:opened:0:0")
        var filter = HistorySelection(webProtocol: .direction)
        func includes(_ source: HistorySelection.Source) -> Bool {
            filter.matches(source: source, mode: .assessment, level: 700, date: date, in: calendar)
        }
        #expect(filter.isActive && includes(.webExchange))
        #expect(!includes(.appleExchange) && !includes(.native))
        #expect(!filter.matches(progress, in: calendar))
        filter.source = .native
        #expect(!includes(.webExchange) && !includes(.native))
        filter = HistorySelection(webProtocol: .matching)
        #expect(!filter.matches(voice, in: calendar))
        filter = HistorySelection(webProtocol: .noWebID)
        #expect(!includes(.webExchange) && includes(.native) && includes(.appleExchange))
        #expect(filter.matches(progress, in: calendar) && filter.matches(voice, in: calendar))
    }

    @Test func inclusiveDayRangeAcrossShortDay() throws {
        let c = calendar
        let start = try #require(c.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let end = try #require(c.date(byAdding: .day, value: 1, to: start))
        #expect(end.timeIntervalSince(start) == 23 * 3600)
        // Both filter controls can carry a time; same local calendar day is still valid.
        let selection = HistorySelection(from: end.addingTimeInterval(-1), through: start)
        #expect(!selection.isInvalid(in: c))
        #expect(selection.matches(mode: .practice, level: 700, date: start, in: c))
        #expect(selection.matches(mode: .practice, level: 700, date: end.addingTimeInterval(-1), in: c))
        #expect(!selection.matches(mode: .practice, level: 700, date: end, in: c))
        #expect(!selection.matches(mode: .practice, level: 700, date: start.addingTimeInterval(-1), in: c))
    }

    @Test func reversedCalendarDatesNeverMatch() {
        let from = Date(timeIntervalSince1970: 1_730_000_000)
        let selection = HistorySelection(from: from, through: from.addingTimeInterval(-172_800))
        #expect(selection.isInvalid(in: calendar))
        #expect(!selection.matches(mode: .assessment, level: 700, date: from, in: calendar))
    }

    @Test func directionFeedbackAndStatusSeparateCheckpointsFromScores() throws {
        let start = Date(timeIntervalSince1970: 1_730_000_000)
        let id = UUID()
        let assessment = try DirectionAttempt(
            line: "\(id.uuidString):1730000000:assessment:700:incomplete:3:3:0:19", for: .assessment)
        let abandoned = try DirectionAttempt(
            line: "\(id.uuidString):1730000000:practice:700:abandoned:2:2:0:15", for: .practice)
        let invalid = try DirectionAttempt(
            line: "\(id.uuidString):1730000000:practice:700:invalid:0:0:1:3", for: .practice)
        var selection = HistorySelection(exercise: .direction, status: .incomplete, feedback: .final,
                                         difficulty: .cents(700), from: start, through: start)
        #expect(selection.matches(assessment, in: calendar))
        #expect(!selection.matches(mode: .assessment, level: 700, date: start, in: calendar))
        #expect(!selection.matches(source: .appleExchange, mode: .assessment, level: 700, date: start, in: calendar))
        selection.status = .completed
        #expect(!selection.matches(assessment, in: calendar))
        #expect(selection.matches(source: .webExchange, mode: .assessment, level: 700, date: start, in: calendar))
        selection = HistorySelection(status: .abandoned, feedback: .immediate)
        #expect(selection.matches(abandoned, in: calendar))
        #expect(!selection.matches(invalid, in: calendar))
        selection.status = .invalid
        #expect(selection.matches(invalid, in: calendar))
        selection.source = .webExchange
        #expect(!selection.matches(invalid, in: calendar))
        selection = HistorySelection(through: start.addingTimeInterval(-86400))
        #expect(!selection.matches(assessment, in: calendar))
        #expect(assessment.id == id && assessment.answered == 3)
    }

    @Test func unknownVocalFieldsNeverMatchSpecificDifficulty() throws {
        let start = Date(timeIntervalSince1970: 1_730_000_000)
        for kind in ["control", "guided", "delayed", "unassisted"] {
            let value = try VocalAttempt.parse("\(UUID().uuidString):1730000000:\(kind):incomplete:opened:0:0")
            var filter = HistorySelection(mode: kind == "unassisted" ? .assessment : .practice,
                                          exercise: kind == "control" ? .control : .matching,
                                          status: .incomplete, from: start, through: start)
            filter.feedback = kind == "delayed" ? .delayed : (kind == "unassisted" ? .unassisted : .guided)
            #expect(filter.matches(value, in: calendar))
            filter.difficulty = .motion(.up)
            #expect(!filter.matches(value, in: calendar))
            filter.difficulty = .cents(25)
            #expect(!filter.matches(value, in: calendar))
            filter.difficulty = nil
            filter.through = start.addingTimeInterval(-86400)
            #expect(!filter.matches(value, in: calendar))
            #expect(!HistorySelection(source: .appleExchange).matches(value, in: calendar))
            #expect(!HistorySelection(status: .completed).matches(value, in: calendar))
        }
    }

    @MainActor @Test func filteringCannotWidenScoreReportsOrChangeDeviceHistory() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = HistoryFolder(url: root.appending(path: "device"))
        let entry = try #require(HistoryEntry(id: UUID(), completedAt: Date(timeIntervalSince1970: 1_730_000_000),
                                              mode: .practice, level: 25, correct: 6))
        try folder.save(entry)
        let path = folder.file(entry.id)
        let prior = try Data(contentsOf: path)
        let history = HistoryStore(root: root)
        #expect(history.hasReportScores(.init(status: .completed, feedback: .immediate), in: calendar))
        for query in [HistorySelection(webProtocol: .direction), .init(exercise: .matching), .init(exercise: .control), .init(status: .incomplete),
                      .init(status: .invalid), .init(status: .abandoned), .init(mode: .assessment),
                      .init(feedback: .guided), .init(source: .webExchange), .init(difficulty: .motion(.up))] {
            #expect(!history.hasReportScores(query, in: calendar))
        }
        #expect(history.entries == [entry])
        #expect(try Data(contentsOf: path) == prior)
    }
}
