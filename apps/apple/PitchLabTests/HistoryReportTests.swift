import Foundation
import Testing
@testable import PitchLab

struct HistoryReportTests {
    @Test func emitsTypedSummaryColumnsInNewestFirstOrder() throws {
        let earlier = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_000.125),
            mode: .practice, level: 700, correct: 7
        ))
        let later = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_001),
            mode: .assessment, level: 1200, correct: 12
        ))
        let text = String(decoding: HistoryReportFormat.csv.encode([earlier, later]), as: UTF8.self)
        #expect(text == "completed_at_utc,mode,difference_cents,correct,total\r\n" +
                "2023-11-14T22:13:21.000Z,assessment,1200,12,20\r\n" +
                "2023-11-14T22:13:20.125Z,practice,700,7,10\r\n")
        #expect(!text.contains(earlier.id.uuidString))
        #expect(!text.contains(later.id.uuidString))
    }

    @Test func emptySnapshotHasOnlyItsHeader() {
        #expect(String(decoding: HistoryReportFormat.csv.encode([]), as: UTF8.self) ==
                "completed_at_utc,mode,difference_cents,correct,total\r\n")
    }
    @Test func markdownIsReadableWithoutExposingIdentifiers() throws {
        let first = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_000.125),
            mode: .practice, level: 700, correct: 7
        ))
        let second = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_001),
            mode: .assessment, level: 1200, correct: 12
        ))
        let text = String(decoding: HistoryReportFormat.markdown.encode([first, second]), as: UTF8.self)
        #expect(text == """
            # PitchLab training history

            Completed device rounds only. Shared and iCloud-only records are excluded.

            | Completed (UTC) | Mode | Difference (cents) | Correct | Total |
            | --- | --- | ---: | ---: | ---: |
            | 2023-11-14T22:13:21.000Z | assessment | 1200 | 12 | 20 |
            | 2023-11-14T22:13:20.125Z | practice | 700 | 7 | 10 |

            """)
        #expect(!text.contains(first.id.uuidString))
        #expect(!text.contains(second.id.uuidString))
        #expect(HistoryReportFormat.markdown.contentType.preferredFilenameExtension == "md")
        #expect(HistoryReportFormat.markdown.filename.hasSuffix(".md"))
    }
}
