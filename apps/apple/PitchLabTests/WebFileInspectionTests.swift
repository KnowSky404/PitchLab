import Foundation
import Testing
@testable import PitchLab

struct WebFileInspectionTests {
    private var source: String {
        get throws {
            let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
            let item = try DirectionExchange.decode(Data(contentsOf: path)).first { $0.isWeb }
            return try #require(item).source
        }
    }
    private func backup(_ rows: String, version: Int = 1) -> String {
        #"{"schemaVersion":\#(version),"syncVersion":\#(version),"sessions":[\#(rows)],"settings":{"theme":"system","volume":35,"difficulty":1200,"solfege":true,"target":90}}"#
    }
    private func history(_ rows: String) -> String {
        #"{"exportVersion":1,"schemaVersion":1,"appVersion":"0.3.0-dev.1","exportedAt":"2026-12-25T12:00:00.123Z","skipped":0,"sessions":[\#(rows)]}"#
    }

    @Test func checksCompletedWebSessionsWithoutApplyingPreferences() throws {
        let row = try source
        let second = row.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let checked = try WebFileInspection(bytes: Data(backup(row + "," + second).utf8))
        #expect(checked.format == .backupV1)
        #expect(checked.practices == 2)
        #expect(checked.assessments == 0)
        let pretty = history(row).replacingOccurrences(of: ",", with: ",\n  ")
        let exported = try WebFileInspection(bytes: Data(pretty.utf8))
        #expect(exported.format == .historyV1)
        #expect(exported.practices == 1)
        #expect(try WebFileInspection(bytes: Data(backup("").utf8)).practices == 0)
    }

    @Test func previewPreservesWebPreferencesWithoutPassingThemToRestore() throws {
        let row = try source
        for version in [1, 2] {
            let original = backup(row, version: version)
            let data = Data(original.utf8)
            let preview = try WebFileInspection(bytes: data)
            #expect(preview.preferences == WebFileInspection.Settings(theme: .system, volume: 35, difficulty: 1200, solfege: true, target: 90))
            #expect(try WebRestoreSource(bytes: data).inspection.preferences == nil)
            let low = original.replacingOccurrences(of: "system", with: "dark")
                .replacingOccurrences(of: #""volume":35,"difficulty":1200,"solfege":true,"target":90"#,
                                      with: #""volume":1,"difficulty":10,"solfege":false,"target":61"#)
            let checked = try WebFileInspection(bytes: Data(low.utf8))
            #expect(checked.preferences == WebFileInspection.Settings(theme: .dark, volume: 1, difficulty: 10, solfege: false, target: 61))
            for (from, to) in [("system", "auto"), ("system", "DARK"), (#""solfege":true"#, #""solfege":1"#),
                               (#""theme":"system""#, #""theme":"light","theme":"system""#),
                               (#""target":90"#, #""target":90,"language":"en""#)] {
                let broken = Data(original.replacingOccurrences(of: from, with: to).utf8)
                #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: broken) }
                #expect(throws: ManualError.invalid) { try WebRestoreSource(bytes: broken) }
            }
        }
        #expect(try WebFileInspection(bytes: Data(history(row).utf8)).preferences == nil)
    }

    @Test func checksRetainedWebSyncVersionWithoutRelaxingNestedRecords() throws {
        let row = try source
        func wrapped(_ rows: String, version: Int = 2) -> Data {
            Data(backup(rows, version: version).utf8)
        }
        let checked = try WebFileInspection(bytes: wrapped(row))
        #expect(checked.format == .backupV2)
        #expect(checked.practices == 1)
        #expect(checked.assessments == 0)
        #expect(try WebFileInspection(bytes: wrapped("")).format == .backupV2)
        let newer = row.replacingOccurrences(of: #""schemaVersion":1"#, with: #""schemaVersion":2"#)
        let export = history(row).replacingOccurrences(of: #""exportVersion":1,"schemaVersion":1"#,
                                                      with: #""exportVersion":2,"schemaVersion":2"#)
        let mismatch = backup(row).replacingOccurrences(of: #""schemaVersion":1,"syncVersion":1"#,
                                                       with: #""schemaVersion":2,"syncVersion":1"#)
        for data in [
            wrapped(row, version: 3), wrapped(newer), wrapped(row + "," + newer),
            wrapped(row + "," + row), wrapped(row.replacingOccurrences(of: "completed", with: "incomplete")),
            Data(export.utf8), Data(mismatch.utf8)
        ] {
            #expect(throws: ManualError.self) { try WebFileInspection(bytes: data) }
        }
        #expect(throws: ManualError.self) { try DirectionExchange.decode(wrapped(row)) }
    }

    @Test func rejectsAmbiguousOrUnsupportedFilesAsAWhole() throws {
        let row = try source
        let valid = backup(row)
        let alias = row.replacingOccurrences(of: "c6ab3821", with: "C6Ab3821")
        let inputs = [
            backup(row + "," + row), backup(row + "," + alias), backup(row + ",{}"),
            valid.replacingOccurrences(of: #""order":1,"#, with: #""order":1,"order":1,"#),
            valid.replacingOccurrences(of: "completed", with: "incomplete"),
            valid.replacingOccurrences(of: "direction\"", with: "vocal\""),
            valid.replacingOccurrences(of: "130.375", with: "131.375"),
            valid.replacingOccurrences(of: "\"volume\":35", with: "\"volume\":0"),
            valid.replacingOccurrences(of: "\"target\":90", with: "\"target\":90,\"target\":80"),
            valid.replacingOccurrences(of: "\"syncVersion\":1", with: "\"syncVersion\":2"),
            history(row).replacingOccurrences(of: "\"skipped\":0", with: "\"skipped\":1"),
            history(row).replacingOccurrences(of: "2026-12-25", with: "2026-02-31"),
            valid + "{}", String(repeating: " ", count: DirectionExchange.limit) + valid,
            #"{"version":1,"entries":[],"format":"pitchlab-apple-history"}"#,
            #"{"entries":[],"format":"pitchlab-direction","version":1}"#
        ]
        for input in inputs {
            #expect(throws: ManualError.self) { try WebFileInspection(bytes: Data(input.utf8)) }
        }
    }

    @Test func opensASelectedCopyWithoutChangingBytesOrRelaxingExchange() async throws {
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let bytes = try Data(backup(source).utf8)
        try bytes.write(to: path, options: .withoutOverwriting)
        let check = try await WebFileInspection.inspect(path)
        #expect(check.practices == 1)
        await #expect(throws: ManualError.invalid) { try await DirectionFileInput.load(path) }
        #expect(try Data(contentsOf: path) == bytes)
    }
}
