import Foundation

/// Compact JSON.stringify subset for pitchlab-exercises v1. The schema fixes
/// every child container, so arbitrary nesting never reaches a general decoder.
enum ExerciseWire {
    enum Shape {
        case backup, row, conditions, trial, event

        var keys: [String] {
            switch self {
            case .backup: ["format", "version", "exportedAt", "attempts"]
            case .row: ["schemaVersion", "attemptId", "appVersion", "protocolId", "protocolVersion",
                        "mode", "status", "startedAt", "endedAt", "durationMs", "conditions", "plannedTrials", "trials"]
            case .conditions: ["tuningHz", "volume", "sampleRateHz", "alternatives", "guess"]
            case .trial: ["order", "events", "response", "responseMs", "replays", "valid", "reason"]
            case .event: ["waveform", "onsetMs", "durationMs", "attackMs", "releaseMs", "frequencyHz", "peakGain"]
            }
        }
    }

    enum Value {
        case text(String), number(Double), valid, null, object(Map), array([Map])

        var wire: String {
            switch self {
            case .text(let s): "\"\(s)\""
            case .number(let d): ExerciseWire.decimal(d)
            case .valid: "true"
            case .null: "null"
            case .object(let m): m.wire
            case .array(let a): "[" + a.map(\.wire).joined(separator: ",") + "]"
            }
        }
    }

    struct Map {
        let shape: Shape
        let values: [String: Value]

        // Match the Web validator's schema order, even if the input has another key order.
        var wire: String {
            "{" + shape.keys.map { "\"\($0)\":" + values[$0]!.wire }.joined(separator: ",") + "}"
        }

        func string(_ key: String) throws -> String {
            guard case let .text(s) = values[key] else { throw Failure.invalid }
            return s
        }

        func number(_ key: String) throws -> Double {
            guard case let .number(d) = values[key] else { throw Failure.invalid }
            return d
        }

        func integer(_ key: String, _ range: ClosedRange<Int>) throws -> Int {
            guard let i = try Int(exactly: number(key)), range.contains(i) else { throw Failure.invalid }
            return i
        }

        func list(_ key: String) throws -> [Map] {
            guard case let .array(a) = values[key] else { throw Failure.invalid }
            return a
        }
    }

    typealias Failure = ComparisonRecord.Failure

    /// Both platforms produce shortest round-trip digits. All allowed numbers
    /// are nonnegative and below 1e9. ECMAScript uses fixed notation down to 1e-6.
    static func decimal(_ value: Double) -> String {
        if value == 0 { return "0" }
        let s = String(value)
        guard let e = s.firstIndex(of: "e"), let exponent = Int(s[s.index(after: e)...]) else {
            return s.hasSuffix(".0") ? String(s.dropLast(2)) : s
        }
        let mantissa = s[..<e]
        if exponent < -6 { return "\(mantissa)e\(exponent)" }
        let digits = mantissa.filter { $0 != "." }
        return "0." + String(repeating: "0", count: max(0, -exponent - 1)) + digits
    }

    struct Reader {
        private let bytes: [UInt8]
        private var i = 0
        init(_ data: Data) throws {
            guard data.count <= ComparisonRecord.limit else { throw Failure.capacity }
            bytes = Array(data)
        }

        mutating func read(_ shape: Shape) throws -> Map {
            let result = try object(shape)
            guard i == bytes.count else { throw Failure.invalid }
            return result
        }

        private mutating func take(_ c: UInt8) -> Bool {
            guard i < bytes.count, bytes[i] == c else { return false }
            i += 1
            return true
        }

        private mutating func word() throws -> String {
            guard take(34) else { throw Failure.invalid }
            let start = i
            while i < bytes.count, i - start <= 40 {
                if take(34) { return String(decoding: bytes[start..<(i - 1)], as: UTF8.self) }
                switch bytes[i] {
                case 45, 46, 48...58, 65...90, 97...122: i += 1
                default: throw Failure.invalid
                }
            }
            throw Failure.invalid
        }

        private mutating func array(_ shape: Shape, limit: Int) throws -> Value {
            guard take(91) else { throw Failure.invalid }
            var rows: [Map] = []
            if take(93) { return .array([]) }
            repeat {
                guard rows.count < limit else { throw Failure.capacity }
                rows.append(try object(shape))
            } while take(44)
            guard take(93) else { throw Failure.invalid }
            return .array(rows)
        }

        private mutating func value(_ key: String) throws -> Value {
            switch key {
            case "attempts": return try array(.row, limit: ComparisonRecord.maxRows)
            case "trials": return try array(.trial, limit: 128)
            case "events": return try array(.event, limit: 32)
            case "conditions": return try .object(object(.conditions))
            case "valid", "reason":
                let expected = key == "valid" ? "true" : "null"
                for c in expected.utf8 where !take(c) { throw Failure.invalid }
                return key == "valid" ? .valid : .null
            case "format", "exportedAt", "attemptId", "appVersion", "protocolId", "mode", "status",
                 "startedAt", "endedAt", "guess", "waveform": return try .text(word())
            default:
                let start = i
                while i < bytes.count, bytes[i] != 44, bytes[i] != 125 {
                    guard i - start < 32, bytes[i] < 128 else { throw Failure.invalid }
                    i += 1
                }
                let s = String(decoding: bytes[start..<i], as: UTF8.self)
                guard let d = Double(s), d >= 0, d <= 86_400_000, decimal(d) == s else { throw Failure.invalid }
                return .number(d)
            }
        }

        private mutating func object(_ shape: Shape) throws -> Map {
            let start = i
            guard take(123) else { throw Failure.invalid }
            let keys = shape.keys
            var fields: [String: Value] = [:]
            for n in keys.indices {
                guard n == 0 || take(44) else { throw Failure.invalid }
                let key = try word()
                guard keys.contains(key), fields[key] == nil, take(58) else { throw Failure.invalid }
                fields[key] = try value(key)
            }
            guard take(125) else { throw Failure.invalid }
            if shape == .row && i - start > 65_536 { throw Failure.capacity }
            return Map(shape: shape, values: fields)
        }
    }
}
