import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct ManualBackupTests {
    private func entry(_ number: Int, mode: DirectionMode = .practice, correct: Int = 7) throws -> HistoryEntry {
        let suffix = String(format: "%012ld", number)
        let id = try #require(UUID(uuidString: "00000000-0000-4000-8000-\(suffix)"))
        return try #require(HistoryEntry(
            id: id, completedAt: Date(timeIntervalSince1970: 1_800_000_000.123),
            mode: mode, level: 1200, correct: correct
        ))
    }

    private let row = #"{"version":1,"id":"00000000-0000-4000-8000-000000000001","completedAt":1800000000123,"mode":"practice","level":1200,"correct":7}"#

    private func document(_ rows: String) -> String {
        #"{"format":"pitchlab-apple-history","version":1,"entries":[\#(rows)]}"#
    }

    @Test func appleOnlyWireFormatAndStableOrdering() throws {
        #expect(ManualBackup.filename == "pitchlab-apple-history.json")
        #expect(ManualBackup.limit == 950_000)
        let first = try entry(1)
        let second = try entry(2, mode: .assessment, correct: 20)
        let imported = try ManualBackup.decode(Data(document(row).utf8))
        #expect(imported == [first])
        let empty = try ManualBackup.encode([])
        #expect(String(decoding: empty, as: UTF8.self) == #"{"entries":[],"format":"pitchlab-apple-history","version":1}"#)
        let data = try ManualBackup.encode([second, first])
        let decoded = try ManualBackup.decode(data)
        #expect(decoded == [first, second])
        let repeated = try ManualBackup.encode(decoded)
        #expect(repeated == data)
        let object = try JSONSerialization.jsonObject(with: data)
        let fields = try #require(object as? [String: Any])
        #expect(Set(fields.keys) == ["entries", "format", "version"])
        let rows = try #require(fields["entries"] as? [[String: Any]])
        #expect(rows.count == 2)
        for item in rows {
            #expect(Set(item.keys) == ["version", "id", "completedAt", "mode", "level", "correct"])
        }
    }

    @Test func rejectsUnrelatedOrMalformedDocuments() throws {
        let empty = document("")
        for value in [
            "", "<html>Sign in</html>", "null", "[]", "[\(row)]", empty + empty,
            #"{"syncVersion":1,"schemaVersion":1,"sessions":[],"settings":{}}"#,
            #"{"format":"pitchlab-apple-history","entries":[]}"#,
            empty.replacingOccurrences(of: "apple", with: "web"),
            empty.replacingOccurrences(of: ":1", with: ":2"),
            empty.replacingOccurrences(of: ":1", with: ":true"),
            empty.replacingOccurrences(of: ":1", with: ":1.0000000000000000001"),
            empty.replacingOccurrences(of: ":1", with: ":1e0"),
            empty.replacingOccurrences(of: "[]", with: "null"),
            empty.replacingOccurrences(of: "]}", with: "],  }"),
            document(row + ",\n"), document(String(row.dropLast())),
        ] {
            #expect(throws: ManualError.invalid) { try ManualBackup.decode(Data(value.utf8)) }
        }
        let utf16 = try #require(empty.data(using: .utf16LittleEndian))
        for data in [utf16, Data([0xFF]), Data([0xEF, 0xBB, 0xBF]) + Data(empty.utf8)] {
            #expect(throws: ManualError.invalid) { try ManualBackup.decode(data) }
        }
    }

    @Test func rejectsExtraFieldsAndDuplicateKeysIncludingEscapedAliases() {
        let empty = document("")
        for field in [#""extra":null"#, #""entries":[]"#, #""version":1"#, #""v\u0065rsion":1"#] {
            let object = "{\(field),\(empty.dropFirst())"
            #expect(throws: ManualError.invalid) { try ManualBackup.decode(Data(object.utf8)) }
        }
        for field in [#""extra":null"#, #""mode":"practice""#, #""correct":7"#, #""corr\u0065ct":7"#] {
            let object = "{\(field),\(row.dropFirst())"
            #expect(throws: ManualError.invalid) { try ManualBackup.decode(Data(document(object).utf8)) }
        }
    }

    @Test func validatesEveryScoreBeforeAcceptingTheBackup() {
        let other = row.replacingOccurrences(of: "000000000001", with: "000000000002")
        for (from, to) in [
            (#""version":1"#, #""version":2"#), ("practice", "other"),
            ("1800000000123", "-1"), ("1200", "999"),
            (#""correct":7"#, #""correct":11"#), (#""correct":7"#, #""correct":0.5"#),
        ] {
            let bad = other.replacingOccurrences(of: from, with: to)
            let data = Data(document(row + "," + bad).utf8)
            #expect(throws: ManualError.invalid) { try ManualBackup.decode(data) }
        }
    }

    @Test func mergeIsIdempotentAndConflictsAbort() throws {
        let first = try entry(1)
        let second = try entry(2)
        let third = try entry(3)
        let conflict = try entry(1, correct: 6)
        let merged = try ManualBackup.merge([second, first], [first, third])
        #expect(merged == [second, first, third])
        let repeated = try ManualBackup.merge(merged, [first, third])
        #expect(repeated == merged)
        #expect(throws: ManualError.conflict) { try ManualBackup.merge([first], [third, conflict]) }
        #expect(throws: ManualError.invalid) { try ManualBackup.merge([first, first], []) }
        #expect(throws: ManualError.invalid) { try ManualBackup.merge([], [first, conflict]) }
        #expect(throws: ManualError.invalid) { try ManualBackup.encode([first, first]) }
        let duplicate = Data(document(row + "," + row).utf8)
        #expect(throws: ManualError.invalid) { try ManualBackup.decode(duplicate) }
    }

    @Test func inclusiveByteLimit() throws {
        var data = Data(document("").utf8)
        data.append(Data(repeating: 32, count: ManualBackup.limit - data.count))
        let empty = try ManualBackup.decode(data)
        #expect(empty.isEmpty)
        data.append(32)
        #expect(throws: ManualError.tooLarge) { try ManualBackup.decode(data) }
    }

    @Test func inclusiveRowLimitAlsoAppliesToTheUnion() throws {
        let full = try (1...5000).map { try entry($0, mode: .assessment, correct: 20) }
        let data = try ManualBackup.encode(full)
        #expect(data.count < ManualBackup.limit)
        let decoded = try ManualBackup.decode(data)
        #expect(decoded == full)
        let extra = try entry(5001)
        let repeatMerge = try ManualBackup.merge(full, full)
        #expect(repeatMerge == full)
        #expect(throws: ManualError.tooLarge) { try ManualBackup.merge(full, [extra]) }
        #expect(throws: ManualError.tooLarge) { try ManualBackup.encode(full + [extra]) }
        let bytes = Data(document(Array(repeating: row, count: 5001).joined(separator: ",")).utf8)
        #expect(bytes.count < ManualBackup.limit)
        #expect(throws: ManualError.tooLarge) { try ManualBackup.decode(bytes) }
    }
}
