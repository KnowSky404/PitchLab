import Foundation

/// The local archive keeps the original Web trials. It has no provider representation.
enum WebSession: Identifiable, Equatable, Sendable {
    case direction(ExchangeRow)
    case vocal(WebVocalInspection, String)

    // Swift String equality folds canonically equivalent Unicode. Distinct
    // original condition bytes under the same ID must conflict, not coalesce.
    static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case let (.direction(a), .direction(b)): a == b
        case let (.vocal(a, x), .vocal(b, y)): a == b && x.utf8.elementsEqual(y.utf8)
        default: false
        }
    }

    var id: String {
        switch self {
        case .direction(let row): row.id
        case .vocal(let row, _): row.id
        }
    }

    var source: String {
        switch self {
        case .direction(let row): row.source
        case .vocal(_, let source): source
        }
    }

    var date: Date {
        switch self {
        case .direction(let row): row.completedAt
        case .vocal(let row, _): row.endedAt
        }
    }

    var traceCount: Int {
        if case .vocal(let row, _) = self { return row.tracedTrials }
        return 0
    }

    var hasConditions: Bool {
        if case .vocal(let row, _) = self { return row.hasConditions }
        return false
    }

    var isVocal: Bool {
        if case .vocal = self { return true }
        return false
    }

    fileprivate init(source: String) throws {
        if source.hasPrefix(#"{"schemaVersion":2,"#) {
            self = .vocal(try WebVocalInspection(source), source)
        } else {
            self = .direction(try ExchangeRow(webSource: source))
        }
    }
}

extension WebSession {
    var start: Date {
        switch self {
        case .direction(let row): row.webStart ?? row.completedAt
        case .vocal(let info, _): info.startedAt
        }
    }
}

enum WebSessionFile {
    static let name = "web-sessions-local-v1.json"

    private struct Local: Codable {
        let format: String
        let version: Int
        let sources: [String]
    }

    // Also used for byte checks and subsets of the already validated local
    // archive. Never use this as an input validator or portable export.
    static func encoded(_ rows: [WebSession]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(Local(format: "pitchlab-local-web-sessions", version: 1,
                                              sources: rows.map(\.source)))
        guard bytes.count <= DirectionExchange.limit else { throw ManualError.invalid }
        return bytes
    }

    static func decode(_ bytes: Data) throws -> [WebSession] {
        guard bytes.count <= DirectionExchange.limit,
              let local = try? JSONDecoder().decode(Local.self, from: bytes), local.sources.count <= 5_000
        else { throw ManualError.invalid }
        var ids = Set<String>()
        let rows = try local.sources.map { source in
            let session = try WebSession(source: source)
            guard ids.insert(session.id).inserted else { throw ManualError.conflict }
            return session
        }
        guard try encoded(rows) == bytes else { throw ManualError.invalid }
        return rows
    }

    static func encode(_ rows: [WebSession]) throws -> Data {
        let bytes = try encoded(rows)
        guard try decode(bytes) == rows else { throw ManualError.invalid }
        return bytes
    }

    /// Export only verified Web sources using the history writer's envelope.
    static func history(_ rows: [WebSession], version: String, at date: Date) throws -> Data {
        let schema = rows.contains(where: \.isVocal) ? 2 : 1
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let stamp = formatter.string(from: date)
        let body = rows.map(\.source).joined(separator: ",")
        let text = #"{"exportVersion":\#(schema),"schemaVersion":\#(schema),"appVersion":"\#(version)","# +
            #""exportedAt":"\#(stamp)","skipped":0,"sessions":[\#(body)]}"#
        let bytes = Data(text.utf8)
        guard try WebFileInspection.sessions(bytes).rows == rows else { throw ManualError.invalid }
        return bytes
    }
}
