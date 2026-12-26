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

    // Frozen Web Training.snapshot → parseBackup, including ready, playing,
    // waiting, cancellation, interruption, volume change, stop and answered states.
    private func interrupted() throws -> [String] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-direction-interrupted-v1.txt")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        try #require(rows.count == 8)
        return rows
    }

    @Test func interruptedDirectionIsSettingsOnlyAcrossBothBackupVersions() async throws {
        let partial = try interrupted()
        let path = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        for version in [1, 2] {
            let rows = try ([source] + partial).joined(separator: ",")
            let data = Data(backup(rows, version: version).utf8)
            try data.write(to: path)
            let checked = try await WebFileInspection.inspect(path)
            #expect(checked.hasInterruptedDirection)
            #expect(checked.practices == 1 && checked.assessments == 0)
            #expect(checked.preferences == .init(theme: .system, volume: 35, difficulty: 1200, solfege: true, target: 90))
            #expect(try Data(contentsOf: path) == data)
            #expect(throws: ManualError.self) { try WebRestoreSource(bytes: data) }
        }
        for row in partial {
            let inspected = try WebFileInspection(bytes: Data(backup(row).utf8))
            #expect(inspected.hasInterruptedDirection && inspected.preferences != nil)
            #expect(inspected.practices == 0 && inspected.assessments == 0)
            #expect(throws: ManualError.self) { try WebFileInspection(bytes: Data(history(row).utf8)) }
            #expect(throws: ManualError.self) { try WebDirection(row) }
            #expect(throws: ManualError.self) { try ExchangeRow(webSource: row) }
            let encoded = String(decoding: try JSONEncoder().encode(row), as: UTF8.self)
            let local = #"{"format":"pitchlab-local-web-sessions","sources":[\#(encoded)],"version":1}"#
            #expect(throws: ManualError.self) { try WebSessionFile.decode(Data(local.utf8)) }
        }
    }

    @Test func interruptedBackupsRejectAmbiguousOrDamagedRecordsBeforeOfferingSettings() throws {
        let rows = try interrupted()
        let edits = [
            (1, #""endedAt":null"#, #""endedAt":"2026-01-02T00:00:01.000Z""#),
            (1, #""replayCount":0"#, #""replayCount":1"#),
            (1, #""reason":"pending""#, #""reason":"audio""#),
            (1, #""responseTimeMs":null"#, #""responseTimeMs":1"#),
            (2, #""valid":true"#, #""valid":false"#),
            (3, #""response":"higher""#, #""response":null"#),
            (3, #""correct":true"#, #""correct":false"#),
            (3, #""signedCents":100"#, #""signedCents":-100"#),
            (3, #""invalid","trials""#, #""abandoned","trials""#),
            (4, #""valid":false"#, #""valid":false,"valid":false"#),
            (5, #""atMs":2125"#, #""atMs":2126"#),
            (5, #""to":12"#, #""to":25"#),
            (6, #""durationMs":2125"#, #""durationMs":2125,"extra":0"#),
            (7, #""accuracy":0.5"#, #""accuracy":1"#),
            (7, #""medianMs":125"#, #""medianMs":0"#),
            (7, #""incomplete""#, #""completed""#)
        ]
        let completed = try source
        for (index, from, to) in edits {
            let changed = rows[index].replacingOccurrences(of: from, with: to)
            try #require(changed != rows[index])
            let mixed = [rows[0], completed, changed].joined(separator: ",")
            #expect(throws: ManualError.self) { try WebFileInspection(bytes: Data(backup(mixed).utf8)) }
        }
        let originalID = try WebDirection(completed).sessionID
        let alias = originalID.replacingOccurrences(of: "-", with: "").uppercased()
        let collision = rows[0].replacingOccurrences(of: "fixture-start", with: alias)
        for mixed in [completed + "," + collision, rows[0] + "," + rows[0]] {
            #expect(throws: ManualError.conflict) { try WebFileInspection(bytes: Data(backup(mixed).utf8)) }
        }
    }

    @Test func settingsOnlyNeverBypassesValidationOfVocalRowsOrAllowsPartialRestore() throws {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-v2.txt")
        let voice = try #require(String(contentsOf: path, encoding: .utf8).split(separator: "\n").first)
        let partial = try interrupted()[7]
        let mixed = backup(partial + "," + voice, version: 2)
        let checked = try WebFileInspection(bytes: Data(mixed.utf8))
        #expect(checked.hasInterruptedDirection && checked.controls == 1 && checked.preferences != nil)
        #expect(throws: ManualError.self) { try WebRestoreSource(bytes: Data(mixed.utf8)) }
        for invalid in [
            mixed.replacingOccurrences(of: "completed", with: "incomplete"),
            mixed.replacingOccurrences(of: "fixture-answered", with: "test-vocal-1"),
            mixed.replacingOccurrences(of: #""volume":35"#, with: #""volume":101"#)
        ] {
            try #require(invalid != mixed)
            #expect(throws: ManualError.self) { try WebFileInspection(bytes: Data(invalid.utf8)) }
        }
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
