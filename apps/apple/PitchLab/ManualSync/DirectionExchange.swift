import Foundation
import PitchLabCore

/// The original source is immutable. Derived fields are only for display and identity.
struct ExchangeRow: Equatable, Sendable, Identifiable {
    let id: String
    let source: String
    let isWeb: Bool
    let webStart: Date?
    let completedAt: Date
    let mode: DirectionMode
    let level: Int
    let correct: Int
    var total: Int { mode.trialCount }

    init(apple: HistoryEntry) throws {
        id = apple.id.uuidString
        source = String(decoding: try DirectionExchange.json(apple), as: UTF8.self)
        isWeb = false
        webStart = nil
        completedAt = apple.completedAt
        mode = apple.mode
        level = apple.level
        correct = apple.correct
    }

    init(webSource: String) throws {
        try self.init(kind: "web-trials", source: webSource)
    }

    fileprivate init(kind: String, source: String) throws {
        guard source.utf8.allSatisfy({ (33...126).contains($0) && $0 != 92 }) else {
            throw ManualError.invalid
        }
        switch kind {
        case "apple-summary":
            guard let entry = try? JSONDecoder().decode(HistoryEntry.self, from: Data(source.utf8)) else {
                throw ManualError.invalid
            }
            self = try ExchangeRow(apple: entry)
            guard self.source == source else { throw ManualError.invalid }
        case "web-trials":
            let web = try WebDirection(source)
            self.source = source
            isWeb = true
            webStart = web.startedAt
            id = Self.key(web.sessionID)
            completedAt = web.endedAt
            mode = web.mode
            level = web.level
            correct = web.correct
        default:
            throw ManualError.invalid
        }
    }

    /// Treat UUID aliases as the same record without changing opaque Web identifiers.
    static func key(_ id: String) -> String {
        if id.count == 32 && id.allSatisfy(\.isHexDigit) {
            var result = id.uppercased()
            for index in [20, 16, 12, 8] {
                result.insert("-", at: result.index(result.startIndex, offsetBy: index))
            }
            return result
        }
        return UUID(uuidString: id)?.uuidString ?? id
    }
}

enum DirectionExchange {
    static let filename = "pitchlab-direction.json"
    static let limit = 950_000
    private static let maxRows = 5_000
    // Local restores must never be mistaken for a portable exchange, even if renamed.
    enum Archive: String {
        case exchange = "pitchlab-direction"
        case restored = "pitchlab-local-web"

        var filename: String {
            self == .exchange ? DirectionExchange.filename : "restored-web-v1.json"
        }
    }

    private struct Envelope: Codable {
        struct Entry: Codable {
            let kind: String
            let source: String
        }

        let entries: [Entry]
        let format: String
        let version: Int
    }

    fileprivate static func json(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value) else { throw ManualError.invalid }
        return data
    }

    static func decode(_ data: Data, archive: Archive = .exchange) throws -> [ExchangeRow] {
        guard data.count <= limit else { throw ManualError.tooLarge }
        var bytes = data
        while bytes.last == 10 || bytes.last == 13 { bytes.removeLast() }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: bytes),
              envelope.format == archive.rawValue, envelope.version == 1 else { throw ManualError.invalid }
        guard envelope.entries.count <= maxRows else { throw ManualError.tooLarge }
        let rows = try envelope.entries.map { try ExchangeRow(kind: $0.kind, source: $0.source) }
        // Enforce canonical order, escaping and field sets, including duplicate keys.
        guard try encode(rows, archive: archive) == bytes else { throw ManualError.invalid }
        return rows
    }

    static func encode(_ rows: [ExchangeRow], archive: Archive = .exchange) throws -> Data {
        try validate(rows)
        guard archive == .exchange || rows.allSatisfy(\.isWeb) else { throw ManualError.invalid }
        let entries = rows.sorted { $0.id < $1.id }.map {
            Envelope.Entry(kind: $0.isWeb ? "web-trials" : "apple-summary", source: $0.source)
        }
        let data = try json(Envelope(entries: entries, format: archive.rawValue, version: 1))
        guard data.count <= limit else { throw ManualError.tooLarge }
        return data
    }

    private static func validate(_ rows: [ExchangeRow]) throws {
        guard rows.count <= maxRows else { throw ManualError.tooLarge }
        guard Set(rows.map(\.id)).count == rows.count else { throw ManualError.invalid }
    }

    static func merge(_ existing: [ExchangeRow], _ incoming: [ExchangeRow]) throws -> [ExchangeRow] {
        try validate(existing)
        try validate(incoming)
        let index = Dictionary(uniqueKeysWithValues: existing.map { ($0.id, $0) })
        var union = existing
        for row in incoming {
            if let old = index[row.id] {
                guard old == row else { throw ManualError.conflict }
            } else {
                union.append(row)
            }
        }
        _ = try encode(union) // Even two valid documents may exceed the limit together.
        return union
    }
}
