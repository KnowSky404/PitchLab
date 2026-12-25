import Foundation
import Testing
@testable import PitchLab

struct WebVocalInspectionTests {
    // One canonical parseVocal result per line from the real Web writer, using
    // synthetic constant frames and silence. No recorded signal or trace.
    private func fixtures() throws -> [String] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-v2.txt")
        let rows = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        try #require(rows.count == 5)
        return rows
    }

    private func backup(_ rows: [String], version: Int = 2) -> Data {
        Data(#"{"schemaVersion":\#(version),"syncVersion":\#(version),"sessions":[\#(rows.joined(separator: ","))],"settings":{"theme":"light","volume":20,"difficulty":100,"solfege":true,"target":80}}"#.utf8)
    }

    @Test func allTracedTrialsMustShareOneWebSpreadRule() throws {
        // Web parseVocal, using the original and current metrics from
        // tests/vocal-compat.test.ts. Reinsert the repeated synthetic points.
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-matching-spread.txt")
        let points = (0..<125).map { i in
            let hz = i.isMultiple(of: 2) ? "434.31853533627884" : "445.75578578542996"
            return "[\(i * 40),\(hz)]"
        }
        let trace = "[" + points.joined(separator: ",") + "]"
        let rows = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map {
            String($0).replacingOccurrences(of: #""trace":null"#, with: #""trace":\#(trace)"#)
        }
        try #require(rows.count == 2)
        for (index, row) in rows.enumerated() {
            let result = try WebVocalInspection(row)
            #expect(result.tracedTrials == 3)
            #expect(result.successes == index * 3)
            let restored = try WebRestoreSource(bytes: backup([row]))
            #expect(restored.rows[0].source.utf8.elementsEqual(row.utf8))
        }
        // Use the first current trial and two legacy trials with the matching
        // summary. Per-trial acceptance would incorrectly validate this.
        let separator = #",{"trialId":"boundary-2""#
        let current = rows[1].components(separatedBy: separator)
        let original = rows[0].components(separatedBy: separator)
        try #require(current.count == 2 && original.count == 2)
        let mixed = (current[0] + separator + original[1])
            .replacingOccurrences(of: #""successful":0,"unsuccessful":3"#, with: #""successful":1,"unsuccessful":2"#)
            .replacingOccurrences(of: #""successRate":0"#, with: #""successRate":0.3333333333333333"#)
        #expect(throws: ManualError.invalid) { try WebVocalInspection(mixed) }
        let invalid = rows[0].replacingOccurrences(of: #""longestMs":40"#, with: #""longestMs":80"#)
        #expect(throws: ManualError.invalid) { try WebVocalInspection(invalid) }
    }

    @Test func traceReproductionRejectsInvalidSamplesOrChangedMetrics() throws {
        let rows = try fixtures()
        for (i, hz) in ["440", "440", "420", "null"].enumerated() {
            let pairs = (0..<125).map { "[\($0 * 40),\(hz)]" }.joined(separator: ",")
            let source = rows[i].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(pairs)]"#)
            let result = try WebVocalInspection(source)
            #expect(result.tracedTrials == (i == 3 ? 3 : 1))
        }
        let control = rows[0]
        let valid = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        for change in [
            "[0,440],[0,440]", "[5000,440]", "[0,59.9]", "[0,1051]", "[null,440]", "[0,440,0]",
            valid + ",[4990,null],[4995,null]", valid.replacingOccurrences(of: ",440]", with: ",441]")
        ] {
            let row = control.replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(change)]"#)
            #expect(throws: ManualError.invalid) { try WebRestoreSource(bytes: backup([rows[1], row])) }
        }
    }

    @Test func mixedFilesAreValidatedBeforeExposingAnySessions() async throws {
        let vector = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "../../../shared/test-vectors/direction-exchange-v1.txt")
        let row = try #require(DirectionExchange.decode(Data(contentsOf: vector)).first { $0.isWeb })
        let vocals = Array(try fixtures().prefix(4))
        let rows = [row.source] + vocals
        let bytes = backup(rows)
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try bytes.write(to: url, options: .withoutOverwriting)
        let result = try await WebFileInspection.inspect(url)
        #expect(result.format == .backupV2)
        #expect(result.preferences == WebFileInspection.Settings(theme: .light, volume: 20, difficulty: 100, solfege: true, target: 80))
        #expect(result.practices == 4 && result.assessments == 1)
        #expect(result.controls == 1 && result.matches == 3)
        #expect(try Data(contentsOf: url) == bytes)
        let export = #"{"exportVersion":2,"schemaVersion":2,"appVersion":"0.3.0-dev.1","exportedAt":"2026-12-25T12:00:00.123Z","skipped":0,"sessions":[\#(rows.joined(separator: ","))]}"#
        let document = Data(export.replacingOccurrences(of: ",", with: ",\n ").utf8)
        let history = try WebFileInspection(bytes: document)
        #expect(history.format == .historyV2 && history.practices == 4 && history.assessments == 1)
        #expect(history.controls == 1 && history.matches == 3)
        #expect(history.preferences == nil)
        for candidate in [bytes, document, backup(vocals)] {
            let source = try WebRestoreSource(bytes: candidate)
            #expect(source.inspection.preferences == nil)
            #expect(source.rows.map(\.source) == (candidate == bytes || candidate == document ? rows : vocals))
            #expect(throws: ManualError.self) { try DirectionExchange.decode(candidate) }
        }
        let alias = vocals[0].replacingOccurrences(of: "test-vocal-1", with: row.id)
        #expect(throws: ManualError.conflict) { try WebFileInspection(bytes: backup([alias, row.source])) }
        #expect(throws: ManualError.self) { try WebFileInspection(bytes: backup(vocals, version: 1)) }
    }

    @Test func storedArchDecisionSurvivesSubtractionAtTheBoundary() throws {
        // Web measured just under 80 cents on the return leg. Subtracting
        // its serialized differences yields exactly 80, with no trace to rescore.
        let arch = try #require(fixtures().last)
        let checked = try WebFileInspection(bytes: backup([arch]))
        #expect(checked.controls == 1 && checked.practices == 1)
        let inconsistent = arch.replacingOccurrences(of: "1981.9030649865008", with: "1982")
        #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: backup([inconsistent])) }
    }

    @Test func canonicalConditionsAndDSPRetainWebSpelling() throws {
        let fixtures = try fixtures()
        let base = fixtures[0].replacingOccurrences(of: #""device":"""#, with: #""device":"测试 / 🎙""#)
            .replacingOccurrences(of: #""echoCancellation":false"#, with: #""echoCancellation":"remote-only""#)
            .replacingOccurrences(of: #""autoGainControl":false"#, with: #""autoGainControl":"all""#)
        func notes(_ text: String) -> String {
            base.replacingOccurrences(of: #""notes":"""#, with: #""notes":"\#(text)""#)
        }
        let max = String(repeating: "🎵", count: 75)
        let escapes = #"  a/b \"\\ ,{\"schemaVersion\":1} \b\t\n\f\r\u0000\u001f  "#
        for text in [max, escapes, "a\u{0301}", "组合\u{2028}行"] {
            let original = notes(text)
            let input = backup([original, fixtures[1]])
            let result = try WebRestoreSource(bytes: input)
            #expect(result.rows.map(\.hasConditions) == [true, false])
            #expect(result.rows[0].source.utf8.elementsEqual(original.utf8))
            #expect(try WebFileInspection(bytes: input).controls == 1)
        }
        for invalid in [notes(max + "a"), notes(#"\uD800"#), notes(#"\u0041"#), notes(#"a\/b"#),
                        notes("line\nbreak"),
                        base.replacingOccurrences(of: "remote-only", with: "local"),
                        base.replacingOccurrences(of: #""device":"测试 / 🎙""#, with: #""device":false"#),
                        base.replacingOccurrences(of: #""noise":"","notes":"""#, with: #""notes":"","noise":"""#)] {
            #expect(throws: ManualError.self) { try WebRestoreSource(bytes: backup([fixtures[1], invalid])) }
        }
    }

    @Test func rejectsInconsistentVocalSessionsInFull() throws {
        let rows = try fixtures()
        let changes: [(Int, String, String)] = [
            (0, "completed\"", "abandoned\""), (0, "steady", "up"),
            (0, #""trace":null"#, #""trace":[]"#), (0, #""notes":"""#, #""notes":"synthetic","notes":"""#),
            (0, #""rateHz":48000"#, #""rateHz":0"#), (0, "10:00:20", "09:00:20"),
            (0, #""startHz":440"#, #""startHz":2000"#), (0, #""volume":24"#, #""volume":24,"volume":24"#),
            (0, #""frames":125"#, #""frames":1"#), (0, #""directionCorrect":true"#, #""directionCorrect":false"#),
            (1, #""targetHz":440"#, #""targetHz":441"#), (1, #""coverage":1"#, #""coverage":0"#),
            (1, #""qualifiedMs":500"#, #""qualifiedMs":499"#), (1, #""corrected":false"#, #""corrected":true"#),
            (1, #""successRate":1"#, #""successRate":0"#), (1, "restart-once", "none"),
            (1, #""guardMs":350"#, #""guardMs":0"#), (1, #""trialCount":1"#, #""trialCount":3"#),
            (2, #""replays":0"#, #""replays":1"#), (2, #""sdCents":"#, #""extra":1,"sdCents":"#),
            (3, "test-vocal-4-3", "test-vocal-4-2"), (3, #""longestMs":0"#, #""longestMs":500"#),
            (3, #""unmeasurable":3"#, #""unmeasurable":2"#), (3, #""durationMs":20000"#, #""durationMs":5000"#)
        ]
        for (index, old, new) in changes {
            var altered = rows
            altered[index] = rows[index].replacingOccurrences(of: old, with: new)
            try #require(altered != rows)
            #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: backup(altered)) }
        }
        #expect(throws: ManualError.conflict) { try WebFileInspection(bytes: backup(rows + rows)) }
    }
}
