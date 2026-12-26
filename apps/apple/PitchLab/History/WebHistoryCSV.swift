import Foundation

/// Reports for the same completed Web rows as a reviewed JSON export.
/// Keep original object order and number spelling, including long binary64 fractions.
enum WebHistoryCSV {
    private struct Field {
        let name: String
        let value: String

        var cell: String {
            get throws {
                var text = value == "null" ? "" : value
                if value.hasPrefix("\"") {
                    text = try JSONDecoder().decode(String.self, from: Data(value.utf8))
                    // Match the Web writer's formula guard for text. Keep signed numbers numeric.
                    for scalar in text.unicodeScalars {
                        if "=+-@\t\r\n".unicodeScalars.contains(scalar) {
                            text.insert("'", at: text.startIndex)
                            break
                        }
                        if !scalar.properties.isWhitespace && scalar.value != 0xFEFF { break }
                    }
                }
                // A quote followed by a combining accent is still a CSV delimiter.
                return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"", options: .literal) + "\""
            }
        }
    }

    /// Split only the outer members of already validated compact JSON.
    /// Never use this helper for validation or accepting an external file.
    private static func parts(_ value: String, array: Bool = false) throws -> [String] {
        let bytes = Array(value.utf8)
        guard bytes.first == (array ? 91 : 123), bytes.last == (array ? 93 : 125), bytes.count > 2
        else { throw ManualError.invalid }
        var start = 1, depth = 0
        var quoted = false, escaped = false
        var result: [String] = []
        for i in 1..<(bytes.count - 1) {
            let b = bytes[i]
            if escaped { escaped = false }
            else if quoted && b == 92 { escaped = true }
            else if b == 34 { quoted.toggle() }
            else if !quoted {
                switch b {
                case 91, 123: depth += 1
                case 93, 125: depth -= 1
                case 44 where depth == 0:
                    result.append(String(decoding: bytes[start..<i], as: UTF8.self))
                    start = i + 1
                default: break
                }
            }
        }
        guard depth == 0, !quoted, !escaped else { throw ManualError.invalid }
        result.append(String(decoding: bytes[start..<(bytes.count - 1)], as: UTF8.self))
        return result
    }

    private static func fields(_ object: String) throws -> [Field] {
        try parts(object).map { pair in
            guard let colon = pair.firstIndex(of: ":") else { throw ManualError.invalid }
            let name = pair[..<colon].dropFirst().dropLast()
            guard name.wholeMatch(of: /[A-Za-z][A-Za-z0-9]*/) != nil else { throw ManualError.invalid }
            return Field(name: String(name), value: String(pair[pair.index(after: colon)...]))
        }
    }

    private static func take(_ fields: [Field], _ names: [String]) throws -> [Field] {
        try names.map { name in
            guard let field = fields.first(where: { $0.name == name }) else { throw ManualError.invalid }
            return field
        }
    }

    private static func nested(_ fields: [Field], _ key: String) throws -> String {
        guard let field = fields.first(where: { $0.name == key }) else { throw ManualError.invalid }
        return field.value
    }

    private static func lines(_ session: WebSession, trials: Bool) throws -> [[Field]] {
        let row = try fields(session.source)
        let spec = try fields(nested(row, "protocol"))
        var common = try take(row, ["sessionId", "module", "startedAt", "status"])
        common += try take(spec, ["protocolId", "protocolVersion", "mode", "feedback"])
        common += try take(row, ["volume"])
        if !trials {
            common += try take(row, ["endedAt", "durationMs", "protocol"])
            common += try fields(nested(row, "summary"))
            common += try take(row, session.isVocal ? ["capture", "conditions"] : ["gain"])
            return [common]
        }

        return try parts(nested(row, "trials"), array: true).map { source in
            let attempt = try fields(source)
            if !session.isVocal { return common + attempt }
            let detail = try take(attempt, ["trialId", "targetHz", "replays"])
            return try common + detail + fields(nested(attempt, "metrics"))
        }
    }

    /// Canonical byte fragments shared with the Markdown writer. Only read
    /// rows after WebSessionFile.history checks the complete selected sources.
    struct ReportFields {
        let spec, gain, config, capture, conditions: String
    }

    static func reportFields(_ session: WebSession) throws -> ReportFields {
        let row = try fields(session.source)
        let spec = try nested(row, "protocol")
        if session.isVocal {
            return try ReportFields(spec: spec, gain: "null", config: nested(fields(spec), "config"),
                                    capture: nested(row, "capture"), conditions: nested(row, "conditions"))
        }
        return try ReportFields(spec: spec, gain: nested(row, "gain"), config: "null",
                                capture: "null", conditions: "null")
    }

    static func encode(_ rows: [WebSession], trials: Bool) throws -> Data {
        guard !rows.isEmpty else { throw ManualError.invalid }
        var keys: [String] = []
        var values: [[String: String]] = []
        for session in rows {
            for line in try lines(session, trials: trials) {
                var cells: [String: String] = [:]
                for field in line {
                    guard cells[field.name] == nil else { throw ManualError.invalid }
                    if !keys.contains(field.name) { keys.append(field.name) }
                    cells[field.name] = try field.cell
                }
                values.append(cells)
            }
        }
        var result = Data(keys.joined(separator: ",").utf8)
        for row in values {
            result.append(contentsOf: "\r\n".utf8)
            result.append(contentsOf: keys.map { row[$0] ?? "\"\"" }.joined(separator: ",").utf8)
            guard result.count <= 4 * DirectionExchange.limit else { throw ManualError.invalid }
        }
        return result
    }
}
