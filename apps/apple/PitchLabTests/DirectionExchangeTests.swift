import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct DirectionExchangeTests {
    private func fixture() throws -> Data {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt"))
    }

    private func fixtureRows() throws -> [ExchangeRow] {
        let rows = try DirectionExchange.decode(fixture())
        try #require(rows.count == 2)
        return rows
    }

    @Test func sharedWireBytesRoundTrip() throws {
        let data = try fixture()
        let rows = try DirectionExchange.decode(data)
        try #require(rows.count == 2)
        #expect(DirectionExchange.filename == "pitchlab-direction.json")
        #expect(rows[0].id == "692B5A66-BA12-4114-8104-06F928304EA9")
        #expect(!rows[0].isWeb)
        #expect(rows[0].level == 700)
        #expect(rows[0].mode == .practice)
        #expect(rows[0].correct == 8)
        #expect(rows[0].total == 10)
        #expect(rows[1].id == "C6AB3821-800F-4486-8D75-FFAB47CC06DE")
        #expect(rows[1].isWeb)
        #expect(rows[1].level == 100)
        #expect(rows[1].mode == .practice)
        #expect(rows[1].correct == 6)
        #expect(rows[1].completedAt == Date(timeIntervalSince1970: 1_800_000_012.303))
        #expect(rows[1].source.contains(#""replayCount":1"#))
        let bytes = try DirectionExchange.encode(rows.reversed())
        #expect(bytes + Data([10]) == data)
    }

    @Test func detailsUseOnlyValidatedImportedTrials() throws {
        let rows = try fixtureRows()
        let native = try #require(rows.first(where: { !$0.isWeb }))
        let web = try #require(rows.first(where: { $0.isWeb }))
        #expect(throws: ManualError.invalid) { try WebDirection(native.source) }
        let projection = try WebDirection(web.source)
        let conditions = projection.detailConditions
        #expect(conditions.minHz == 110)
        #expect(conditions.maxHz == 880)
        #expect(conditions.volumePercent == 35)
        #expect(abs(conditions.gain - 0.056) < 1e-10)
        #expect(conditions.allowsReplay)
        let detail = projection.detailTrials
        let first = try #require(detail.first)
        #expect(first.firstHz == 218.90984788227624)
        #expect(first.secondHz == 206.62338220913756)
        #expect(first.signedCents == -100)
        #expect(first.responseTimeMs == 125.875)
        #expect(first.replayCount == 1)
        #expect(detail.map(\.id) == Array(1...10))
        #expect(detail.filter(\.correct).count == 6)
        #expect(detail.filter { $0.expected == .higher }.count == 5)
        for trial in detail {
            #expect(trial.correct == (trial.response == trial.expected))
        }
        #expect(throws: ManualError.invalid) { try WebDirection(web.source + " ") }
    }

    @Test func restoredAccuracyUsesWebStartTimeAndOnlyTheSelectedSettings() async throws {
        let fixtures = try fixtureRows()
        let source = fixtures[1].source
        let id = try WebDirection(source).sessionID
        func copy(_ index: Int) -> String {
            source.replacingOccurrences(of: id, with: "round\(index)")
                .replacingOccurrences(of: "08:00:00.000Z", with: "08:00:0\(index).000Z")
        }
        // All end times match, but Web orders the rounds by start time.
        let rows = try [3, 0, 6, 2, 5, 4, 1].map { try ExchangeRow(webSource: copy($0)) }
        let louder = try ExchangeRow(webSource: copy(7)
            .replacingOccurrences(of: #""volume":35,"gain":0.05600000000000001"#, with: #""volume":50,"gain":0.08"#))
        let wider = try ExchangeRow(webSource: copy(8)
            .replacingOccurrences(of: #""minHz":110"#, with: #""minHz":109"#))
        let reader = WebDirection.TrendReader()
        let group = rows + [louder, wider]
        let points = try await reader.read(group, selected: rows[1].id)
        #expect(points.map(\.id) == ["round2", "round3", "round4", "round5", "round6"])
        #expect(points.allSatisfy { $0.correct == 6 && $0.total == 10 })
        let single = try await reader.read(group, selected: wider.id)
        #expect(single.isEmpty)
        let pair = try await reader.read(Array(rows.prefix(2)), selected: rows[0].id)
        #expect(pair.map(\.id) == ["round0", "round3"])
        await #expect(throws: ManualError.conflict) { try await reader.read(group, selected: "unknown") }
        await #expect(throws: ManualError.conflict) { try await reader.read(group + [rows[0]], selected: rows[0].id) }
        await #expect(throws: ManualError.conflict) { try await reader.read(fixtures, selected: fixtures[1].id) }
    }

    private func wire(_ source: String, kind: String = "web-trials") throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let entries = try encoder.encode([["kind": kind, "source": source]])
        return Data(#"{"entries":"#.utf8) + entries + Data(#","format":"pitchlab-direction","version":1}"#.utf8)
    }

    @Test func rejectsNoncanonicalOuterDocumentsAndDuplicates() throws {
        let data = try fixture()
        let rows = try DirectionExchange.decode(data)
        let compact = try DirectionExchange.encode(rows)
        let text = String(decoding: compact, as: UTF8.self)
        let crlf = try DirectionExchange.decode(compact + Data([13, 10]))
        #expect(crlf == rows)
        for bad in [
            " " + text, text + " ", text + text, "<html></html>", "[]",
            text.replacingOccurrences(of: "pitchlab-direction", with: "pitchlab-apple-history"),
            text.replacingOccurrences(of: "apple-summary", with: "unknown"),
            text.replacingOccurrences(of: #""version":1"#, with: #""version":1,"version":1"#),
            text.replacingOccurrences(of: #""version":1"#, with: #""version":2"#),
            text.replacingOccurrences(of: #""version":1"#, with: #""extra":0,"version":1"#),
        ] {
            #expect(throws: ManualError.invalid) { try DirectionExchange.decode(Data(bad.utf8)) }
        }
        let tooLarge = Data(repeating: 32, count: DirectionExchange.limit + 1)
        #expect(throws: ManualError.tooLarge) { try DirectionExchange.decode(tooLarge) }
        #expect(throws: ManualError.tooLarge) { try DirectionExchange.encode(Array(repeating: rows[0], count: 5001)) }
        #expect(throws: ManualError.invalid) { try DirectionExchange.encode(rows + rows) }
        #expect(throws: ManualError.invalid) { try DirectionExchange.merge(rows + rows, []) }
    }

    @Test func strictAppleSummaryAndConflicts() throws {
        let rows = try fixtureRows()
        let apple = rows[0]
        for source in [
            apple.source.lowercased(),
            apple.source.replacingOccurrences(of: #""correct":8"#, with: #""correct":11"#),
            apple.source.replacingOccurrences(of: #""correct":8"#, with: #""correct":8,"correct":8"#),
            apple.source.replacingOccurrences(of: #""correct":8"#, with: #""correct":8.0"#),
            apple.source.replacingOccurrences(of: #""version":1"#, with: #""version":1,"extra":true"#),
        ] {
            let invalid = try wire(source, kind: "apple-summary")
            #expect(throws: ManualError.invalid) { try DirectionExchange.decode(invalid) }
        }
        let id = try #require(UUID(uuidString: apple.id))
        let changed = try #require(HistoryEntry(
            id: id, completedAt: apple.completedAt, mode: apple.mode, level: apple.level, correct: 9
        ))
        let conflict = try ExchangeRow(apple: changed)
        #expect(throws: ManualError.conflict) { try DirectionExchange.merge(rows, [conflict]) }
        let merged = try DirectionExchange.merge([rows[1]], rows)
        #expect(merged == [rows[1], rows[0]])
        let again = try DirectionExchange.merge(merged, rows)
        #expect(again == merged)
    }

    @Test func uuidAliasesCollideWithoutRewritingOpaqueIdentifiers() throws {
        let rows = try fixtureRows()
        let original = rows[1].id.lowercased()
        let appleID = rows[0].id.lowercased()
        for alias in [appleID, appleID.replacingOccurrences(of: "-", with: "")] {
            let source = rows[1].source.replacingOccurrences(of: original, with: alias)
            let web = try DirectionExchange.decode(wire(source))
            #expect(web[0].id == rows[0].id)
            #expect(web[0].source == source)
            #expect(throws: ManualError.conflict) { try DirectionExchange.merge(rows, web) }
        }
        let opaque = "Case.Sensitive_id-1"
        let web = try DirectionExchange.decode(wire(rows[1].source.replacingOccurrences(of: original, with: opaque)))
        #expect(web[0].id == opaque)
    }

    @Test func rejectsTamperedWebTrialsConditionsAndTotals() throws {
        let web = try fixtureRows()[1]
        let changes: [(String, String)] = [
            ("0.3.0-dev.1", "bad/value"), ("0.3.0-dev.1", String(repeating: "A", count: 129)),
            (web.id.lowercased(), "bad id"), ("2027-01", "1999-01"), ("2027-01-15", "2027-02-30"),
            (".303Z", "Z"), ("completed", "incomplete"),
            (#""volume":35"#, #""volume":0"#), ("0.05600000000000001", "0.056"),
            ("12303.75", "-1"), ("12303.75", "12303.750"), ("sine", "square"),
            (#""minHz":110"#, #""minHz":300"#), (#""maxHz":880"#, #""maxHz":150"#),
            (#""replay":true"#, #""replay":false"#), (#""difficulty":100"#, #""difficulty":101"#),
            (#""replayCount":1"#, #""replayCount":-1"#), ("206.62338220913756", "207"),
            (#""order":1,"#, #""order":2,"#), ("-1\",\"firstHz", "-2\",\"firstHz"),
            (#""signedCents":-100"#, #""signedCents":100"#), ("higher", "other"),
            (#""correct":false"#, #""correct":true"#), ("125.875", "-1"),
            (#""valid":true"#, #""valid":false"#), (#""reason":null"#, #""reason":"audio""#),
            (#""meanMs":130.375"#, #""meanMs":130.376"#), (#""medianMs":130.375"#, #""medianMs":0"#),
            (#""correct":6"#, #""correct":5"#), (#""accuracy":0.6"#, #""accuracy":0.5"#),
            (#""schemaVersion":1"#, #""schemaVersion":2"#),
            (#""gain":"#, #""gain":1,"gain":"#), (#""valid":true"#, #""valid":true,"notes":0"#),
        ]
        for (from, to) in changes {
            let changed = web.source.replacingOccurrences(of: from, with: to)
            try #require(changed != web.source)
            let bad = try wire(changed)
            #expect(throws: ManualError.invalid) { try DirectionExchange.decode(bad) }
        }
    }

    @Test func assessmentRequiresBothBalanceAndOneListen() throws {
        // Every response is correct, even in the unbalanced control.
        func assessment(increases: Int, replays: Int) throws -> Data {
            let trials = (1...20).map { i in
                let higher = i <= increases
                let hz = higher ? 880 : 220
                let cents = higher ? 1200 : -1200
                let answer = higher ? "higher" : "lower"
                return #"{"order":\#(i),"trialId":"a-\#(i)","firstHz":440,"secondHz":\#(hz),"signedCents":\#(cents),"# +
                    #""response":"\#(answer)","correct":true,"responseTimeMs":90,"replayCount":\#(replays),"valid":true,"reason":null}"#
            }
            let source = #"{"schemaVersion":1,"appVersion":"1","sessionId":"a","module":"direction","protocol":{"# +
                #""protocolId":"pitch-direction","protocolVersion":1,"mode":"assessment","difficulty":1200,"# +
                #""minHz":110,"maxHz":880,"tuningHz":440,"waveform":"sine","durationMs":400,"gapMs":200,"# +
                #""attackMs":12,"releaseMs":25,"gainPolicy":"fixed","peakGain":0.16,"replay":false,"feedback":"final","trialCount":20},"# +
                #""volume":50,"gain":0.08,"volumeChange":null,"startedAt":"2027-01-01T00:00:00.000Z","endedAt":"2027-01-01T00:00:30.000Z","# +
                #""durationMs":30000,"status":"completed","trials":[\#(trials.joined(separator: ","))],"summary":{"valid":20,"invalid":0,"# +
                #""answered":20,"correct":20,"omissions":0,"accuracy":1,"meanMs":90,"medianMs":90}}"#
            return try wire(source)
        }
        let decoded = try DirectionExchange.decode(assessment(increases: 10, replays: 0))
        #expect(decoded.first?.mode == .assessment)
        #expect(decoded.first?.correct == 20)
        #expect(decoded.first?.total == 20)
        let sample = try #require(decoded.first?.source)
        let backup = #"{"schemaVersion":1,"syncVersion":1,"sessions":[\#(sample)],"settings":{"theme":"light","volume":50,"difficulty":1200,"solfege":false,"target":80}}"#
        let check = try WebFileInspection(bytes: Data(backup.utf8))
        #expect(check.practices == 0)
        #expect(check.assessments == 1)
        let replayed = try assessment(increases: 10, replays: 1)
        let unbalanced = try assessment(increases: 9, replays: 0)
        #expect(throws: ManualError.invalid) { try DirectionExchange.decode(replayed) }
        #expect(throws: ManualError.invalid) { try DirectionExchange.decode(unbalanced) }
    }

    @Test func webNumberNotationAndByteBoundedUnion() throws {
        let web = try fixtureRows()[1]
        for literal in ["0", "0.000001", "1.2e-7", "100000000000000000000", "1e+21"] {
            let source = web.source.replacingOccurrences(of: "12303.75", with: literal)
            let input = try wire(source)
            let rows = try DirectionExchange.decode(input)
            let output = try DirectionExchange.encode(rows)
            #expect(output == input)
        }
        let many = try (0..<300).map { i in
            let source = web.source.replacingOccurrences(of: web.id.lowercased(), with: "web-history-\(i)")
            return try DirectionExchange.decode(wire(source))[0]
        }
        let first = Array(many.prefix(150))
        let last = Array(many.suffix(150))
        _ = try DirectionExchange.encode(first)
        _ = try DirectionExchange.encode(last)
        #expect(throws: ManualError.tooLarge) { try DirectionExchange.merge(first, last) }
    }
}
