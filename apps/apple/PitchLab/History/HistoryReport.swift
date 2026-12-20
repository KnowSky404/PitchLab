import Foundation

/// Local training reports, not backup or sync formats. All exported values are
/// generated from typed model fields; the record ID is used only to sort ties.
enum HistoryReportFormat: Sendable {
    case csv
    case markdown

    func encode(_ entries: [HistoryEntry]) -> Data {
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        timestamp.timeZone = TimeZone(secondsFromGMT: 0)
        let ordered = entries.sorted {
            $0.completedAt == $1.completedAt
                ? $0.id.uuidString < $1.id.uuidString : $0.completedAt > $1.completedAt
        }
        let separator: String
        var report: String
        switch self {
        case .csv:
            separator = ","
            report = "completed_at_utc,mode,difference_cents,correct,total\r\n"
        case .markdown:
            separator = " | "
            report = """
            # PitchLab training history

            Completed device rounds only. Shared and iCloud-only records are excluded.

            | Completed (UTC) | Mode | Difference (cents) | Correct | Total |
            | --- | --- | ---: | ---: | ---: |

            """
        }
        for row in ordered {
            let fields = [timestamp.string(from: row.completedAt), row.mode.rawValue,
                          String(row.level), String(row.correct), String(row.total)]
            let columns = fields.joined(separator: separator)
            switch self {
            case .csv: report += columns + "\r\n"
            case .markdown: report += "| " + columns + " |\n"
            }
        }
        return Data(report.utf8)
    }
}
