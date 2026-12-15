import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct HistoryFolderTests {
    private let time = Date(timeIntervalSince1970: 1_800_000_000.1237)

    private func entry(id: UUID = UUID(), correct: Int = 7) throws -> HistoryEntry {
        try #require(HistoryEntry(id: id, completedAt: time, mode: .practice, level: 700, correct: correct))
    }

    private func withFile(_ test: (HistoryFolder) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try test(HistoryFolder(url: root.appendingPathComponent("History")))
    }

    @Test(arguments: DirectionMode.allCases)
    func onlyCompletedRoundsHaveHistory(mode: DirectionMode) throws {
        let id = UUID()
        var round = try DirectionRound(mode: mode, level: 100) { 0.25 }
        for i in 0..<mode.trialCount {
            #expect(HistoryEntry(id: id, completedAt: time, round: round) == nil)
            let request = round.play()
            let token = try #require(request)
            var stopped = round
            stopped.interrupt()
            #expect(HistoryEntry(id: id, completedAt: time, round: stopped) == nil)
            stopped.end()
            #expect(HistoryEntry(id: id, completedAt: time, round: stopped) == nil)
            round.finish(token: token, success: true, now: Double(i))
            #expect(HistoryEntry(id: id, completedAt: time, round: round) == nil)
            round.answer(.higher, now: Double(i))
            round.next()
        }
        let saved = try #require(HistoryEntry(id: id, completedAt: time, round: round))
        #expect(saved.id == id)
        #expect(saved.mode == mode)
        #expect(saved.level == 100)
        #expect(saved.total == mode.trialCount)
        #expect(saved.correct == mode.trialCount / 2)
    }

    @Test func validatesConstructedEntries() {
        let id = UUID()
        for mode in DirectionMode.allCases {
            for level in DirectionRound.levels {
                for correct in [0, mode.trialCount] {
                    #expect(HistoryEntry(id: id, completedAt: time, mode: mode, level: level, correct: correct) != nil)
                }
            }
            for score in [-1, mode.trialCount + 1, Int.max] {
                #expect(HistoryEntry(id: id, completedAt: time, mode: mode, level: 100, correct: score) == nil)
            }
            #expect(HistoryEntry(id: id, completedAt: time, mode: mode, level: 99, correct: 1) == nil)
        }
        for value in [Double.nan, .infinity, -.infinity, 0, 4_102_444_800, .greatestFiniteMagnitude] {
            let date = Date(timeIntervalSince1970: value)
            #expect(HistoryEntry(id: id, completedAt: date, mode: .practice, level: 10, correct: 1) == nil)
        }
    }

    @Test func minimalVersionedEncodingAndMillisecondIdentity() throws {
        let original = try entry()
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(HistoryEntry.self, from: data)
        #expect(decoded == original)
        #expect(original.completedAt == Date(timeIntervalSince1970: 1_800_000_000.124))
        let object = try JSONSerialization.jsonObject(with: data)
        let fields = try #require(object as? [String: Any])
        #expect(Set(fields.keys) == ["version", "id", "completedAt", "mode", "level", "correct"])
        #expect(fields["completedAt"] as? Int64 == 1_800_000_000_124)
        #expect(fields["version"] as? Int == 1)
        #expect(fields["mode"] as? String == "practice")
    }

    @Test func malformedAndExtendedEntriesAreRejected() throws {
        let data = try JSONEncoder().encode(entry())
        let object = try JSONSerialization.jsonObject(with: data)
        let fields = try #require(object as? [String: Any])
        let mutations: [(String, Any)] = [
            ("version", 2), ("version", true), ("id", "bad-id"), ("mode", "unknown"),
            ("level", 600), ("correct", -1), ("correct", 11), ("correct", 2.5),
            ("completedAt", 0), ("completedAt", Int64.max), ("completedAt", 1_800_000_000_000.5),
            ("notes", "extra field"),
        ]
        for (key, value) in mutations {
            var invalid = fields
            invalid[key] = value
            let bytes = try JSONSerialization.data(withJSONObject: invalid)
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(HistoryEntry.self, from: bytes)
            }
        }
        for key in fields.keys {
            var invalid = fields
            invalid[key] = nil
            let bytes = try JSONSerialization.data(withJSONObject: invalid)
            #expect(throws: DecodingError.self) {
                try JSONDecoder().decode(HistoryEntry.self, from: bytes)
            }
        }
    }

    @Test func restartAppendAndBackupExclusion() throws {
        try withFile { file in
            let first = try entry()
            let second = try entry(correct: 9)
            let empty = try file.load()
            #expect(empty.isEmpty)
            try file.save(first)
            try file.save(first)
            let restarted = HistoryFolder(url: file.url)
            let initial = try restarted.load()
            #expect(initial == [first])
            try restarted.save(second)
            let reopened = try HistoryFolder(url: file.url).load()
            #expect(Set(reopened.map(\.id)) == Set([first.id, second.id]))
            let attributes = try file.url.resourceValues(forKeys: [.isExcludedFromBackupKey])
            #expect(attributes.isExcludedFromBackup == true)
        }
    }

    @Test func corruptOrConflictingFilesAreNeverReplaced() throws {
        try withFile { file in
            let first = try entry()
            let conflict = try entry(id: first.id, correct: first.correct + 1)
            try file.save(first)
            #expect(throws: HistoryFolder.Failure.conflictingID) { try file.save(conflict) }
            let preserved = try file.load()
            #expect(preserved == [first])
            let url = file.file(first.id)
            let mismatched = try JSONEncoder().encode(entry())
            for invalid in [Data(), Data("[{".utf8), mismatched] {
                try invalid.write(to: url)
                #expect(throws: (any Error).self) { try file.load() }
                #expect(throws: (any Error).self) { try file.save(first) }
                let retained = try Data(contentsOf: url)
                #expect(retained == invalid)
            }
        }
    }
}
