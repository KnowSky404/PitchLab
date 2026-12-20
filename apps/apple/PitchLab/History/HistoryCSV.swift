import Foundation

/// Human-readable completed summaries; deliberately not a backup or sync schema.
enum HistoryCSV {
    static func encode(_ entries: [HistoryEntry]) -> Data {
        let timestamp = ISO8601DateFormatter()
        timestamp.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        timestamp.timeZone = TimeZone(secondsFromGMT: 0)
        var csv = "completed_at_utc,mode,difference_cents,correct,total\r\n"
        let ordered = entries.sorted {
            $0.completedAt == $1.completedAt
                ? $0.id.uuidString < $1.id.uuidString : $0.completedAt > $1.completedAt
        }
        // All fields come from typed timestamps/enums/integers, never user text.
        for row in ordered {
            csv += "\(timestamp.string(from: row.completedAt)),\(row.mode.rawValue),\(row.level),\(row.correct),\(row.total)\r\n"
        }
        return Data(csv.utf8)
    }
}
