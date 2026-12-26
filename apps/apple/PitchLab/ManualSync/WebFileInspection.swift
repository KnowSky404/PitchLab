import Foundation
import PitchLabCore

/// Inspection receives only aggregate counts and validated preferences. A separate
/// restore request receives validated session sources and never receives preferences.
struct WebFileInspection: Equatable, Sendable {
    enum Format: Sendable { case backupV1, backupV2, historyV1, historyV2 }
    let format: Format
    let practices: Int
    let assessments: Int
    let controls: Int
    let matches: Int
    let preferences: Settings?
    let hasInterruptedRounds: Bool

    private struct Header: Decodable {
        let schemaVersion: Int
        let syncVersion: Int?
        let exportVersion: Int?
        let settings: Settings?
        let appVersion: String?
        let exportedAt: String?
        let skipped: Int?
    }

    struct Settings: Decodable, Equatable, Sendable {
        enum Theme: String, Decodable, Sendable { case system, light, dark }
        let theme: Theme
        let volume: Int
        let difficulty: Int
        let solfege: Bool
        let target: Int
    }

    static func inspect(_ url: URL) async throws -> Self {
        try await Self(bytes: DirectionFileInput.selectedBytes(url))
    }

    init(bytes: Data) throws {
        self = try Self.parse(bytes, inspecting: true).inspection
    }

    private init(
        format: Format, practices: Int, assessments: Int, controls: Int, matches: Int,
        preferences: Settings?, hasInterruptedRounds: Bool
    ) {
        self.format = format
        self.practices = practices
        self.assessments = assessments
        self.controls = controls
        self.matches = matches
        self.preferences = preferences
        self.hasInterruptedRounds = hasInterruptedRounds
    }

    static func sessions(_ bytes: Data) throws -> (inspection: Self, rows: [WebSession]) {
        let result = try parse(bytes, inspecting: false)
        guard !result.sessions.isEmpty else { throw ManualError.invalid }
        return (result.inspection, result.sessions)
    }

    private static func parse(
        _ bytes: Data, inspecting: Bool
    ) throws -> (inspection: Self, sessions: [WebSession]) {
        let format: Format
        guard bytes.count <= DirectionExchange.limit,
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              (1...2).contains(header.schemaVersion) else { throw ManualError.invalid }
        // Strip formatting outside strings only. Each session is subsequently
        // reconstructed byte for byte, including canonical Web string escapes.
        var quoted = false
        var escaped = false
        var compact = [UInt8]()
        for byte in bytes {
            if !quoted && [9, 10, 13, 32].contains(byte) { continue }
            guard byte >= 32, quoted || (33...126).contains(byte) else { throw ManualError.invalid }
            if escaped { escaped = false }
            else if byte == 34 { quoted.toggle() }
            else if byte == 92 && quoted { escaped = true }
            compact.append(byte)
        }
        guard !quoted, let source = String(validating: compact, as: UTF8.self) else { throw ManualError.invalid }
        let prefix: String
        let suffix: String
        if let s = header.settings {
            // Web sync retains the higher envelope version even for a Direction-only union.
            guard header.syncVersion == header.schemaVersion,
                  (1...100).contains(s.volume), DirectionRound.levels.contains(s.difficulty),
                  (60...100).contains(s.target) else { throw ManualError.invalid }
            prefix = #"{"schemaVersion":\#(header.schemaVersion),"syncVersion":\#(header.schemaVersion),"sessions":["#
            suffix = #"],"settings":{"theme":"\#(s.theme.rawValue)","volume":\#(s.volume),"difficulty":\#(s.difficulty),"solfege":\#(s.solfege),"target":\#(s.target)}}"#
            format = header.schemaVersion == 2 ? .backupV2 : .backupV1
        } else {
            guard header.exportVersion == header.schemaVersion, header.skipped == 0,
                  let version = header.appVersion, version.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
                  let date = header.exportedAt else { throw ManualError.invalid }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let stamp = formatter.date(from: date), formatter.string(from: stamp) == date
            else { throw ManualError.invalid }
            prefix = #"{"exportVersion":\#(header.schemaVersion),"schemaVersion":\#(header.schemaVersion),"appVersion":"\#(version)","exportedAt":"\#(date)","skipped":0,"sessions":["#
            suffix = "]}"
            format = header.schemaVersion == 2 ? .historyV2 : .historyV1
        }
        guard source.hasPrefix(prefix), source.hasSuffix(suffix),
              source.count >= prefix.count + suffix.count else { throw ManualError.invalid }
        let records = source.dropFirst(prefix.count).dropLast(suffix.count)
        var ids = Set<String>()
        var sessions: [WebSession] = []
        var interrupted = 0
        var practices = 0
        var controls = 0
        var matches = 0
        if !records.isEmpty {
            // A quote inside a condition is escaped and cannot begin this delimiter.
            // Direction keeps its strictly ASCII transfer format.
            let start = #"{"schemaVersion":"#
            guard records.hasPrefix(start) else { throw ManualError.invalid }
            for tail in records.dropFirst(start.count).components(separatedBy: "," + start) {
                try Task.checkCancellation()
                if header.schemaVersion == 2, tail.hasPrefix("2,") {
                    let row = start + tail
                    switch try WebVocalInspection.check(row, settingsOnly: inspecting && header.settings != nil) {
                    case .interrupted(let id):
                        guard ids.insert(id).inserted else { throw ManualError.conflict }
                        interrupted += 1
                    case .completed(let vocal):
                        guard ids.insert(vocal.id).inserted else { throw ManualError.conflict }
                        if !inspecting { sessions.append(.vocal(vocal, row)) }
                        if vocal.control { controls += 1 } else { matches += 1 }
                        if !vocal.assessment { practices += 1 }
                    }
                } else {
                    guard tail.utf8.allSatisfy({ (33...126).contains($0) && $0 != 92 }) else {
                        throw ManualError.invalid
                    }
                    if inspecting, header.settings != nil {
                        let checked = try WebDirection.inspectForSettings(start + tail)
                        guard ids.insert(checked.key).inserted else { throw ManualError.conflict }
                        if checked.completedMode == nil { interrupted += 1 }
                        if checked.completedMode == .practice { practices += 1 }
                        continue
                    }
                    let web = try ExchangeRow(webSource: start + tail)
                    guard ids.insert(web.id).inserted else { throw ManualError.conflict }
                    if !inspecting { sessions.append(.direction(web)) }
                    if web.mode == .practice { practices += 1 }
                }
            }
        }
        // Unlike sync backups, Web only promotes a history export when it contains vocals.
        guard format != .historyV2 || controls + matches > 0 else { throw ManualError.invalid }
        return (Self(format: format, practices: practices, assessments: ids.count - practices - interrupted,
                     controls: controls, matches: matches,
                     preferences: inspecting ? header.settings : nil, hasInterruptedRounds: interrupted > 0), sessions)
    }
}
