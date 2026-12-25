import Foundation
import PitchLabCore

/// Read-only compatibility check for files written by Web with supported completed
/// sessions. Only the inspection screen receives the five validated Web preferences.
/// Never retain the selected bytes, identities or trial details.
struct WebFileInspection: Equatable, Sendable {
    enum Format: Sendable { case backupV1, backupV2, historyV1, historyV2 }
    let format: Format
    let practices: Int
    let assessments: Int
    let controls: Int
    let matches: Int
    let preferences: Settings?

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
        format: Format, practices: Int, assessments: Int, controls: Int, matches: Int, preferences: Settings?
    ) {
        self.format = format
        self.practices = practices
        self.assessments = assessments
        self.controls = controls
        self.matches = matches
        self.preferences = preferences
    }

    static func directionBackup(_ bytes: Data) throws -> (inspection: Self, rows: [ExchangeRow]) {
        let result = try parse(bytes, inspecting: false)
        guard result.inspection.format == .backupV1 || result.inspection.format == .backupV2,
              !result.rows.isEmpty, result.inspection.controls == 0, result.inspection.matches == 0
        else { throw ManualError.invalid }
        return result
    }

    private static func parse(_ bytes: Data, inspecting: Bool) throws -> (inspection: Self, rows: [ExchangeRow]) {
        let format: Format
        guard bytes.count <= DirectionExchange.limit,
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              (1...2).contains(header.schemaVersion) else { throw ManualError.invalid }
        // The supported Web strings are identifiers, UTC timestamps and fixed
        // protocol constants. None require escapes or embedded whitespace.
        var quoted = false
        var compact = [UInt8]()
        for byte in bytes {
            if !quoted && [9, 10, 13, 32].contains(byte) { continue }
            guard (33...126).contains(byte), byte != 92 else { throw ManualError.invalid }
            if byte == 34 { quoted.toggle() }
            compact.append(byte)
        }
        let source = String(decoding: compact, as: UTF8.self)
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
            guard inspecting, header.exportVersion == header.schemaVersion, header.skipped == 0,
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
        var rows: [ExchangeRow] = []
        var practices = 0
        var controls = 0
        var matches = 0
        if !records.isEmpty {
            // Only session roots in the canonical writers start with this key.
            let start = #"{"schemaVersion":"#
            guard records.hasPrefix(start) else { throw ManualError.invalid }
            for tail in records.dropFirst(start.count).components(separatedBy: "," + start) {
                try Task.checkCancellation()
                if inspecting, header.schemaVersion == 2, tail.hasPrefix("2,") {
                    let vocal = try WebVocalInspection(start + tail)
                    guard ids.insert(vocal.id).inserted else { throw ManualError.conflict }
                    if vocal.control { controls += 1 } else { matches += 1 }
                    if !vocal.assessment { practices += 1 }
                } else {
                    let web = try ExchangeRow(webSource: start + tail)
                    guard ids.insert(web.id).inserted else { throw ManualError.conflict }
                    if !inspecting { rows.append(web) }
                    if web.mode == .practice { practices += 1 }
                }
            }
        }
        // Unlike sync backups, Web only promotes a history export when it contains vocals.
        guard format != .historyV2 || controls + matches > 0 else { throw ManualError.invalid }
        return (Self(format: format, practices: practices, assessments: ids.count - practices,
                     controls: controls, matches: matches,
                     preferences: inspecting ? header.settings : nil), rows)
    }
}
