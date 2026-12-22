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
        let selection = HistorySelection(mode: .assessment, level: 700)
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
}
