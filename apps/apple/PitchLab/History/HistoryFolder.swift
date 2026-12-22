import Foundation
import PitchLabCore

/// Shared archives contain only the final Pitch Direction v1 score and its comparison conditions.
struct HistoryEntry: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let completedAt: Date
    let mode: DirectionMode
    let level: Int
    let correct: Int
    var total: Int { mode.trialCount }

    init?(id: UUID, completedAt: Date, round: DirectionRound) {
        guard let result = round.result else { return nil }
        self.init(id: id, completedAt: completedAt, mode: round.mode, level: round.level, correct: result.correct)
    }

    init?(id: UUID, completedAt: Date, mode: DirectionMode, level: Int, correct: Int) {
        // Normalize to Unix milliseconds before comparing local and remote copies.
        // A fixed 2000..<2100 UTC window makes validation independent of device clock skew.
        let milliseconds = (completedAt.timeIntervalSince1970 * 1000).rounded()
        guard (946_684_800_000..<4_102_444_800_000).contains(milliseconds),
              DirectionRound.levels.contains(level), (0...mode.trialCount).contains(correct)
        else { return nil }
        self.id = id
        self.completedAt = Date(timeIntervalSince1970: milliseconds / 1000)
        self.mode = mode
        self.level = level
        self.correct = correct
    }

    private enum CodingKeys: String, CodingKey, CaseIterable {
        case version, id, completedAt, mode, level, correct
    }

    // A typed CodingKeys container would silently skip unfamiliar fields.
    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Field.self)
        let values = try decoder.container(keyedBy: CodingKeys.self)
        guard fields.allKeys.count == CodingKeys.allCases.count,
              try values.decode(Int.self, forKey: .version) == 1,
              let mode = DirectionMode(rawValue: try values.decode(String.self, forKey: .mode)),
              let entry = try HistoryEntry(
                id: values.decode(UUID.self, forKey: .id),
                completedAt: Date(timeIntervalSince1970: Double(values.decode(Int64.self, forKey: .completedAt)) / 1000),
                mode: mode,
                level: values.decode(Int.self, forKey: .level),
                correct: values.decode(Int.self, forKey: .correct)
              )
        else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "Invalid Pitch Direction history entry"
            ))
        }
        self = entry
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(1, forKey: .version)
        try values.encode(id, forKey: .id)
        try values.encode(Int64((completedAt.timeIntervalSince1970 * 1000).rounded()), forKey: .completedAt)
        try values.encode(mode.rawValue, forKey: .mode)
        try values.encode(level, forKey: .level)
        try values.encode(correct, forKey: .correct)
    }
}

/// One protected file per UUID. Moving a file on the same volume atomically
/// changes eligibility without exposing local metadata in a CloudKit payload.
struct HistoryFolder: Sendable {
    enum Failure: Error { case conflictingID, invalidFile }
    let url: URL

    func file(_ id: UUID) -> URL { url.appending(path: id.uuidString + ".json") }

    func load() throws -> [HistoryEntry] {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            )
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
        return try files.filter { $0.pathExtension == "json" }.map { path in
            let row = try JSONDecoder().decode(HistoryEntry.self, from: Data(contentsOf: path))
            guard path.lastPathComponent == file(row.id).lastPathComponent else { throw Failure.invalidFile }
            return row
        }
    }

    func load(_ id: UUID) throws -> HistoryEntry {
        let row = try JSONDecoder().decode(HistoryEntry.self, from: Data(contentsOf: file(id)))
        guard row.id == id else { throw Failure.invalidFile }
        return row
    }

    func save(_ entry: HistoryEntry) throws {
        try prepare()
        let path = file(entry.id)
        if FileManager.default.fileExists(atPath: path.path) {
            let saved = try JSONDecoder().decode(HistoryEntry.self, from: Data(contentsOf: path))
            guard saved == entry else { throw Failure.conflictingID }
            return
        }
        try JSONEncoder().encode(entry).write(to: path, options: [.atomic, .completeFileProtection])
    }

    func move(_ id: UUID, to destination: HistoryFolder) throws {
        try destination.prepare()
        try FileManager.default.moveItem(at: file(id), to: destination.file(id))
    }

    private func prepare() throws {
        var directory = url
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }
}
