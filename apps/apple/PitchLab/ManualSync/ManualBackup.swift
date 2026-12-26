import Foundation

/// Apple score summaries have a separate filename and schema from Web sessions.
enum ManualBackup {
    static let filename = "pitchlab-apple-history.json"
    static let limit = 950_000
    static let maxEntries = 5_000
    private static let format = "pitchlab-apple-history"

    private struct Envelope: Codable {
        let format: String
        let version: Int
        let entries: [HistoryEntry]
    }

    static func decodeScore(_ data: Data) throws -> HistoryEntry {
        guard try fieldCount(in: data) == 6,
              let row = try? JSONDecoder().decode(HistoryEntry.self, from: data) else { throw ManualError.invalid }
        return row
    }

    static func decode(_ data: Data) throws -> [HistoryEntry] {
        guard data.count <= limit else { throw ManualError.tooLarge }
        let fields = try fieldCount(in: data)
        guard let backup = try? JSONDecoder().decode(Envelope.self, from: data),
              backup.format == format, backup.version == 1
        else { throw ManualError.invalid }
        try validate(backup.entries)
        guard fields == 3 + 6 * backup.entries.count else { throw ManualError.invalid }
        return backup.entries
    }

    // Foundation can silently collapse duplicate keys and accept trailing commas.
    // In v1 all required keys and values are ASCII and no string contains a colon.
    // After typed decoding, any extra colon proves an unknown or repeated field,
    // and the format does not need JSON escapes.
    private static func fieldCount(in data: Data) throws -> Int {
        var count = 0
        var inString = false
        var previous: UInt8?
        for byte in data {
            switch byte {
            case 9, 10, 13, 32: continue
            case UInt8(ascii: ":"): count += 1
            // v1 has only integer literals. Prevent rounding an unknown version
            // or timestamp into an accepted integer during typed decoding.
            case UInt8(ascii: "\""): inString.toggle()
            case UInt8(ascii: "\\"): throw ManualError.invalid
            case UInt8(ascii: "."), UInt8(ascii: "e"), UInt8(ascii: "E"):
                guard inString else { throw ManualError.invalid }
            case UInt8(ascii: "}"), UInt8(ascii: "]"):
                guard previous != UInt8(ascii: ",") else { throw ManualError.invalid }
            case 33...126: break
            default: throw ManualError.invalid
            }
            previous = byte
        }
        return count
    }

    static func encode(_ entries: [HistoryEntry]) throws -> Data {
        try validate(entries)
        let ordered = entries.sorted { $0.id.uuidString < $1.id.uuidString }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let backup = Envelope(format: format, version: 1, entries: ordered)
        guard let data = try? encoder.encode(backup) else { throw ManualError.invalid }
        guard data.count <= limit else { throw ManualError.tooLarge }
        return data
    }

    private static func validate(_ entries: [HistoryEntry]) throws {
        guard entries.count <= maxEntries else { throw ManualError.tooLarge }
        guard Set(entries.map(\.id)).count == entries.count else { throw ManualError.invalid }
    }

    /// Preserve the existing sequence. Only an identical record may appear on both sides.
    static func merge(_ existing: [HistoryEntry], _ incoming: [HistoryEntry]) throws -> [HistoryEntry] {
        try validate(existing)
        try validate(incoming)
        let byID = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        var merged = existing
        for entry in incoming {
            if let prior = byID[entry.id] {
                guard prior == entry else { throw ManualError.conflict }
            } else {
                guard merged.count < maxEntries else { throw ManualError.tooLarge }
                merged.append(entry)
            }
        }
        return merged
    }
}
