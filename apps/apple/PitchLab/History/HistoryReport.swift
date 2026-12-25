import Foundation

/// Local training reports, not backup or sync formats. All exported values are
/// generated from typed model fields; the record ID is used only to sort ties.
enum HistoryReportFormat: Sendable {
    case csv
    case markdown
    case json

    private struct JSONReport: Encodable {
        let format = "pitchlab-apple-history-report"
        let version = 1
        let scope = "device-only"
        let rows: [Row]
    }

    private struct Row: Encodable {
        let completed_at_utc, mode: String
        let difference_cents, correct, total: Int

        var columns: [String] {
            [completed_at_utc, mode, String(difference_cents), String(correct), String(total)]
        }
    }

    func encode(_ entries: [HistoryEntry]) throws -> Data {
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        timestamp.timeZone = TimeZone(secondsFromGMT: 0)
        let ordered = entries.sorted {
            $0.completedAt == $1.completedAt
                ? $0.id.uuidString < $1.id.uuidString : $0.completedAt > $1.completedAt
        }
        let rows = ordered.map { entry in
            Row(completed_at_utc: timestamp.string(from: entry.completedAt), mode: entry.mode.rawValue,
                difference_cents: entry.level, correct: entry.correct, total: entry.total)
        }
        switch self {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(JSONReport(rows: rows))
        case .csv:
            let header = "completed_at_utc,mode,difference_cents,correct,total\r\n"
            return Data((header + rows.map { $0.columns.joined(separator: ",") + "\r\n" }.joined()).utf8)
        case .markdown:
            let header = """
            # PitchLab training history

            Completed device rounds only. Shared and iCloud-only records are excluded.

            | Completed (UTC) | Mode | Difference (cents) | Correct | Total |
            | --- | --- | ---: | ---: | ---: |

            """
            return Data((header + rows.map { "| " + $0.columns.joined(separator: " | ") + " |\n" }.joined()).utf8)
        }
    }
}
