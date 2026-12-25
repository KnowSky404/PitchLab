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
        let text = String(decoding: try HistoryReportFormat.csv.encode([earlier, later]), as: UTF8.self)
        #expect(text == "completed_at_utc,mode,difference_cents,correct,total\r\n" +
                "2023-11-14T22:13:21.000Z,assessment,1200,12,20\r\n" +
                "2023-11-14T22:13:20.125Z,practice,700,7,10\r\n")
        #expect(!text.contains(earlier.id.uuidString))
        #expect(!text.contains(later.id.uuidString))
    }

    @Test func emptySnapshotHasOnlyItsHeader() throws {
        #expect(String(decoding: try HistoryReportFormat.csv.encode([]), as: UTF8.self) ==
                "completed_at_utc,mode,difference_cents,correct,total\r\n")
    }
    @Test func jsonReportContainsOnlyVersionedDeviceSummaries() throws {
        let old = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_000.125),
            mode: .practice, level: 700, correct: 7
        ))
        let new = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_700_000_002),
            mode: .assessment, level: 1200, correct: 14
        ))
        let data = try HistoryReportFormat.json.encode([old, new])
        #expect(data == (try HistoryReportFormat.json.encode([new, old])))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys) == ["format", "version", "scope", "rows"])
        #expect(json["format"] as? String == "pitchlab-apple-history-report")
        #expect(json["version"] as? Int == 1)
        #expect(json["scope"] as? String == "device-only")
        let rows = try #require(json["rows"] as? [[String: Any]])
        try #require(rows.count == 2)
        #expect(rows.allSatisfy {
            Set($0.keys) == ["completed_at_utc", "mode", "difference_cents", "correct", "total"]
        })
        #expect(rows.map { $0["completed_at_utc"] as? String } ==
                ["2023-11-14T22:13:22.000Z", "2023-11-14T22:13:20.125Z"])
        #expect(rows.map { $0["mode"] as? String } == ["assessment", "practice"])
        #expect(rows.map { $0["difference_cents"] as? Int } == [1200, 700])
        #expect(rows.map { $0["correct"] as? Int } == [14, 7])
        #expect(rows.map { $0["total"] as? Int } == [20, 10])
        #expect(!String(decoding: data, as: UTF8.self).contains(new.id.uuidString))
        #expect(throws: ManualError.invalid) { try ManualBackup.decode(data) }
        #expect(throws: ManualError.invalid) { try DirectionExchange.decode(data) }
        #expect(HistoryReportFormat.json.contentType.preferredFilenameExtension == "json")
        #expect(HistoryReportFormat.json.filename == "pitchlab-apple-history-report.json")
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
        let text = String(decoding: try HistoryReportFormat.markdown.encode([first, second]), as: UTF8.self)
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
