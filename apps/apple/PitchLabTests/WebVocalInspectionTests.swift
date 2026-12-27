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

    // Frozen VocalRun with a synthetic clock, fake input and silent reference.
    // Only the settings checker may accept these canonical v2 sync rows.
    private func interruptedVocals() throws -> [String] {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-interrupted-v2.txt")
        let rows = try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
        try #require(rows.count == 8)
        return rows
    }

    @Test func interruptedVocalsPermitOnlySettingsAndNeverBecomeCompletedSessions() async throws {
        let rows = try interruptedVocals()
        let checked = try WebFileInspection(bytes: backup(rows))
        #expect(checked.hasInterruptedRounds && checked.format == .backupV2)
        #expect(checked.preferences == .init(theme: .light, volume: 20, difficulty: 100, solfege: true, target: 80))
        #expect(checked.assessments == 0 && checked.practices == 0 && checked.controls == 0 && checked.matches == 0)
        for row in rows {
            // Different modules, statuses, notes and retained observations must
            // produce the same settings projection, without IDs or partial results.
            #expect(try WebFileInspection(bytes: backup([row])) == checked)
            #expect(throws: ManualError.invalid) { try WebVocalInspection(row) }
            #expect(throws: ManualError.invalid) { try WebRestoreSource(bytes: backup([row])) }
        }
        #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: backup(rows, version: 1)) }
        let history = #"{"exportVersion":2,"schemaVersion":2,"appVersion":"0.3.0-dev.1","exportedAt":"2026-02-05T00:00:00.000Z","skipped":0,"sessions":[\#(rows[7])]}"#
        #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: Data(history.utf8)) }

        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-direction-interrupted-v1.txt")
        let direction = try #require(String(contentsOf: source, encoding: .utf8).split(separator: "\n").first)
        let mixed = try backup([String(direction)] + rows + Array(fixtures().prefix(4)))
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try mixed.write(to: file)
        let result = try await WebFileInspection.inspect(file)
        #expect(result.hasInterruptedRounds && result.preferences == checked.preferences)
        #expect(result.practices == 3 && result.assessments == 1 && result.controls == 1 && result.matches == 3)
        #expect(throws: ManualError.invalid) { try WebRestoreSource(bytes: mixed) }
        #expect(try Data(contentsOf: file) == mixed)
    }

    @Test func interruptedVocalSettingsRejectAliasAndCrossModuleCollisions() throws {
        let rows = try interruptedVocals()
        let complete = try fixtures()[0]
        let alias = "f91bbfc4-59db-4175-8048-6c335afdc238"
        let key = "vocal-control-marker"
        let a = rows[0].replacingOccurrences(of: key, with: alias)
        let b = rows[0].replacingOccurrences(of: key, with: alias.uppercased())
        let direction = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-direction-interrupted-v1.txt")
        let first = try #require(String(contentsOf: direction, encoding: .utf8).split(separator: "\n").first)
        for pair in [
            [rows[7], rows[7]], [a, b],
            [complete, rows[0].replacingOccurrences(of: key, with: "test-vocal-1")],
            [rows[0].replacingOccurrences(of: key, with: "fixture-start"), String(first)]
        ] {
            #expect(throws: ManualError.conflict) { try WebFileInspection(bytes: backup(pair)) }
        }
    }

    @Test func invalidInterruptedVocalRowsBlockAllSettingsIncludingInMixedFiles() throws {
        let rows = try interruptedVocals()
        let complete = try fixtures()[0]
        let samples = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let changes: [(Int, String, String)] = [
            (0, "vocal-control-marker", ""), (0, "vocal-control-marker", "bad/id"),
            (0, #""durationMs":0"#, #""durationMs":1"#),
            (0, #""endedAt":null"#, #""endedAt":"2026-02-04T00:00:00.000Z""#),
            (1, "abandoned\"", "completed\""), (1, #""abandoned":1"#, #""abandoned":0"#),
            (2, #""invalid":1"#, #""invalid":0"#), (2, "invalid\"", "unknown\""),
            (3, "restart-once", "none"), (4, #""rateHz":48000"#, #""rateHz":0"#),
            (5, #""trials":[]"#, #""phase":"respond","trials":[]"#),
            (6, #""trace":null,"#, ""), (6, "vocal-one-1", "vocal-one-2"),
            (6, #""replays":0"#, #""replays":1"#), (6, #""targetHz":440"#, #""targetHz":445"#),
            (7, #""durationMs":13000"#, #""durationMs":9999"#),
            (7, #""endedAt":"2026-02-04T00:00:13.000Z""#, #""endedAt":null"#),
            (7, "2026-02-04T00:00:13", "2026-02-03T00:00:13"),
            (7, #""missing":1"#, #""missing":2"#), (7, #""successRate":1"#, #""successRate":0.5"#),
            (7, "[40,440]", "[0,440]"), (7, "[40,440]", "[40,5000]"),
            (7, "[40,440]", "[40]"), (7, "[40,440]", "[40,null]"),
            (7, "[\(samples)]", "null"), (7, "[\(samples)]", "[]")
        ]
        for (index, from, to) in changes {
            let altered = rows[index].replacingOccurrences(of: from, with: to)
            try #require(altered != rows[index])
            #expect(throws: ManualError.invalid) { try WebFileInspection(bytes: backup([complete, altered])) }
        }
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

extension WebVocalInspectionTests {
    private func vocal(_ source: String) throws -> WebSession {
        .vocal(try WebVocalInspection(source), source)
    }

    @Test func restoredSeriesUsesExactWebConditionsAndOrderedRecentStarts() async throws {
        let seed = try fixtures()[1]
        func sample(_ day: Int, notes: String = "é") -> String {
            seed.replacingOccurrences(of: "test-vocal-2", with: "session-\(day)")
                .replacingOccurrences(of: "2026-01-01", with: "2026-01-0\(day)")
                .replacingOccurrences(of: #""notes":"""#, with: #""notes":"\#(notes)""#)
        }
        let rows = try [3, 1, 5, 6, 2, 4].map { try vocal(sample($0)) }
        let reader = WebVocalInspection.SeriesReader()
        let other = try [
            sample(7, notes: "e\u{301}"),
            sample(8).replacingOccurrences(of: #""volume":24"#, with: #""volume":25"#),
            sample(9).replacingOccurrences(of: #""replays":0"#, with: #""replays":1"#),
            sample(7, notes: "other").replacingOccurrences(of: "session-7", with: "other")
        ].map(vocal)
        let series = try await reader.read(rows + other, selected: rows[1].id)
        #expect(!series.control && series.count == 6)
        #expect(series.report.trials == 6 && series.report.holdMs?.count == 6)
        let expected = [4, 0, 5, 2, 3].map { rows[$0].date.addingTimeInterval(-20) }
        #expect(series.recent.map(\.startedAt) == expected)
        #expect(series.recent.allSatisfy { $0.holdMs == 500 && $0.success == 1 && $0.meanError == 0 })
        for (key, value) in [(#""channelCount":1"#, #""channelCount":2"#),
                              (#""tolerance":25"#, #""tolerance":50"#)] {
            let alternate = try vocal(sample(7).replacingOccurrences(of: key, with: value))
            let distinct = try await reader.read([rows[0], alternate], selected: alternate.id)
            #expect(distinct.count == 1)
        }
        await #expect(throws: ManualError.self) { try await reader.read(rows + rows, selected: rows[0].id) }
        await #expect(throws: ManualError.self) { try await reader.read(rows, selected: "absent") }
    }

    @Test func restoredSeriesDoesNotTurnMissingMeasurementsIntoZeroes() async throws {
        let rows = try fixtures().map(vocal)
        let reader = WebVocalInspection.SeriesReader()
        let control = try await reader.read(rows, selected: rows[0].id)
        #expect(control.control && control.count == 1)
        #expect(control.recent.first?.direction == 1)
        #expect(control.recent.first?.holdMs == nil)
        let matching = try await reader.read(rows, selected: rows[2].id)
        let failed = try #require(matching.recent.first)
        #expect(failed.success == 0 && failed.initialError == 80.5370350302443)
        #expect(failed.holdMs == nil && failed.direction == nil)
        let silent = try await reader.read(rows, selected: rows[3].id)
        let point = try #require(silent.recent.first)
        #expect(point.trials == 3 && point.measurable == 0 && point.coverage == 0)
        #expect(point.success == nil && point.stability == nil && point.initialError == nil)
        #expect(point.meanError == nil && point.holdMs == nil && point.direction == nil)
    }
}

extension WebVocalInspectionTests {
    @Test func groupReportUsesTrialDistributionsAndIndependentSampleCounts() async throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/web-vocal-paired-v2.txt")
        let assessment = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
        let rows = try (fixtures() + [assessment]).map(vocal)
        let reader = WebVocalInspection.SeriesReader()
        // Two unassisted sessions, one silent and one mixed. The guided
        // trial at the same pitch belongs to a different group.
        let series = try await reader.read(rows, selected: rows[5].id)
        let report = series.report
        #expect(report.successes == 1 && report.measurable == 2 && report.trials == 6)
        #expect(report.corrections == 0)
        let coverage = try #require(report.coverage)
        #expect(coverage.count == 6 && coverage.minimum == 0 && coverage.upperMedian == 0 && coverage.maximum == 100)
        let initial = try #require(report.initialError)
        #expect(initial.count == 2 && initial.minimum == 0 && initial.maximum == 80.5370350302443)
        #expect(initial.upperMedian == initial.maximum)
        #expect(report.stability?.count == 2 && report.meanError?.count == 2)
        #expect(report.holdMs?.count == 1 && report.holdMs?.upperMedian == 500)

        let silent = try await reader.read([rows[3]], selected: rows[3].id)
        #expect(silent.report.coverage?.count == 3 && silent.report.coverage?.maximum == 0)
        #expect(silent.report.stability == nil && silent.report.initialError == nil)
        #expect(silent.report.meanError == nil && silent.report.holdMs == nil)
        let control = try await reader.read(rows, selected: rows[0].id)
        #expect(control.report.measurable == 1 && control.report.direction == 1)
        #expect(control.report.holdMs == nil && control.report.initialError == nil)
        let sample = WebVocalInspection.Series.Distribution([9, 3, 4])
        let odd = try #require(sample)
        #expect(odd.minimum == 3 && odd.upperMedian == 4 && odd.maximum == 9)
    }

    @Test func feedbackComparisonRequiresEligibleTrialsOnBothSides() async throws {
        // Web parseVocal applied to the unassisted fixture with the existing guided,
        // delayed and silent trial metrics (one success, one failure, one missing).
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-paired-v2.txt")
        let assessment = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
        let original = try fixtures()
        let all = try (original + [assessment]).map(vocal)
        let reader = WebVocalInspection.SeriesReader()
        for index in [1, 5] {
            let series = try await reader.read(all, selected: all[index].id)
            #expect(series.comparisons.count == 1)
            let pair = try #require(series.comparisons.first)
            #expect(pair.hz == 440)
            #expect(pair.guided.successes == 1 && pair.guided.measurable == 1)
            #expect(pair.unassisted.successes == 1 && pair.unassisted.measurable == 2)
            // The two policy-specific trend series are still separate.
            #expect(series.count == (index == 1 ? 1 : 2))
        }
        for index in [0, 2, 3] {
            let series = try await reader.read(all, selected: all[index].id)
            #expect(series.comparisons.isEmpty)
        }
        for (key, value) in [(#""channelCount":1"#, #""channelCount":2"#),
                             (#""volume":24"#, #""volume":25"#),
                             (#""notes":"""#, #""notes":"different""#),
                             (#""replays":0"#, #""replays":1"#),
                             (#""tolerance":25"#, #""tolerance":50"#)] {
            let changed = try vocal(original[1].replacingOccurrences(of: key, with: value))
            let result = try await reader.read([changed, all[5]], selected: all[5].id)
            #expect(result.comparisons.isEmpty)
        }

        func set(_ row: String) -> String {
            row.replacingOccurrences(of: #""source":"fixed""#, with: #""source":"set""#)
                .replacingOccurrences(of: #""targets":[440]"#, with: #""targets":[440,441]"#)
        }
        let guided = try vocal(set(original[1]))
        let differentDraw = try vocal(set(assessment).replacingOccurrences(of: #""targetHz":440"#, with: #""targetHz":441"#))
        let different = try await reader.read([guided, differentDraw], selected: guided.id)
        #expect(different.comparisons.isEmpty)
        let same = try await reader.read([guided, vocal(set(assessment))], selected: guided.id)
        #expect(same.comparisons.first?.unassisted.measurable == 2)
    }
}
