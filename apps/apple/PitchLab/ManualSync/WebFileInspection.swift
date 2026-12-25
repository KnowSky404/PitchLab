import Foundation
import PitchLabCore

/// Read-only compatibility check for files written by Web with completed Direction v1
/// sessions. Do not retain the selected bytes, settings, identities or trial details.
struct WebFileInspection: Equatable, Sendable {
    let includesSettings: Bool
    let practices: Int
    let assessments: Int

    private struct Header: Decodable {
        let schemaVersion: Int
        let syncVersion: Int?
        let exportVersion: Int?
        let settings: Settings?
        let appVersion: String?
        let exportedAt: String?
        let skipped: Int?
    }

    private struct Settings: Decodable {
        let theme: String
        let volume: Int
        let difficulty: Int
        let solfege: Bool
        let target: Int
    }

    static func inspect(_ url: URL) async throws -> Self {
        try await Self(bytes: DirectionFileInput.selectedBytes(url))
    }

    init(bytes: Data) throws {
        guard bytes.count <= DirectionExchange.limit,
              let header = try? JSONDecoder().decode(Header.self, from: bytes),
              header.schemaVersion == 1 else { throw ManualError.invalid }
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
            guard header.syncVersion == 1, ["system", "light", "dark"].contains(s.theme),
                  (1...100).contains(s.volume), DirectionRound.levels.contains(s.difficulty),
                  (60...100).contains(s.target) else { throw ManualError.invalid }
            prefix = #"{"schemaVersion":1,"syncVersion":1,"sessions":["#
            suffix = #"],"settings":{"theme":"\#(s.theme)","volume":\#(s.volume),"difficulty":\#(s.difficulty),"solfege":\#(s.solfege),"target":\#(s.target)}}"#
            includesSettings = true
        } else {
            guard header.exportVersion == 1, header.skipped == 0,
                  let version = header.appVersion, version.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
                  let date = header.exportedAt else { throw ManualError.invalid }
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            guard let stamp = formatter.date(from: date), formatter.string(from: stamp) == date
            else { throw ManualError.invalid }
            prefix = #"{"exportVersion":1,"schemaVersion":1,"appVersion":"\#(version)","exportedAt":"\#(date)","skipped":0,"sessions":["#
            suffix = "]}"
            includesSettings = false
        }
        guard source.hasPrefix(prefix), source.hasSuffix(suffix),
              source.count >= prefix.count + suffix.count else { throw ManualError.invalid }
        let records = source.dropFirst(prefix.count).dropLast(suffix.count)
        var ids = Set<String>()
        var count = 0
        if !records.isEmpty {
            // A canonical completed Web session starts with schemaVersion, and
            // no nested protocol, summary or trial uses that key.
            let start = #"{"schemaVersion":1,"#
            guard records.hasPrefix(start) else { throw ManualError.invalid }
            for tail in records.dropFirst(start.count).components(separatedBy: "," + start) {
                try Task.checkCancellation()
                let web = try WebDirection(start + tail)
                guard ids.insert(ExchangeRow.key(web.sessionID)).inserted else { throw ManualError.conflict }
                if web.mode == .practice { count += 1 }
            }
        }
        practices = count
        assessments = ids.count - count
    }
}
