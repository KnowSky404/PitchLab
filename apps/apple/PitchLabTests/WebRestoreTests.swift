import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
private final class OfflineCloud: HistoryCloud {
    var calls = 0
    func account() throws -> String { calls += 1; throw HistoryCloudError.unavailable }
    func fetch(for account: String) throws -> [HistoryEntry] { calls += 1; return [] }
    func upload(_ entries: [HistoryEntry], for account: String) throws { calls += 1 }
}

@MainActor
struct WebRestoreTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var file: URL { root.appending(path: "manual/restored-web-v1.json") }
    private func cleanup() { try? FileManager.default.removeItem(at: root) }

    private func fixture() throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        let row = try DirectionExchange.decode(Data(contentsOf: url)).first { $0.isWeb }
        return try #require(row).source
    }

    private func backup(_ rows: [String], version: Int = 2) -> Data {
        Data(#"{"schemaVersion":\#(version),"syncVersion":\#(version),"sessions":[\#(rows.joined(separator: ","))],"settings":{"theme":"dark","volume":44,"difficulty":1200,"solfege":false,"target":80}}"#.utf8)
    }

    private var vocalStore: VocalHistory { VocalHistory(folder: root.appending(path: "vocals")) }
    private var mixedFile: URL { root.appending(path: "manual").appending(path: WebSessionFile.name) }

    private func vocalRows() throws -> [String] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-v2.txt")
        return try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    @Test func isolatedOctaveSamplesRemainInsideThePlotBorder() {
        let octave = 1200 * log2(880.0 / 440)
        #expect(PitchPlotScale.offset(cents: octave, span: 1200, height: 96) == 45)
        #expect(PitchPlotScale.offset(cents: -octave, span: 1200, height: 96) == -45)
        #expect(PitchPlotScale.offset(cents: 0, span: 1200, height: 96) == 0)
        #expect(PitchPlotScale.x(milliseconds: 0, width: 300) == 6)
        #expect(PitchPlotScale.x(milliseconds: 2500, width: 300) == 150)
        #expect(PitchPlotScale.x(milliseconds: 4999, width: 300) < 294)
    }

    @Test func neverConnectAcrossMissingPitchOrAnExtendedGap() {
        typealias Point = VocalResponseTrace.Observation
        let first = Point(elapsedMs: 0, frequencyHz: 440)
        let missing = Point(elapsedMs: 40, frequencyHz: nil)
        let next = Point(elapsedMs: 60, frequencyHz: 438)
        #expect(!first.connects(to: nil))
        #expect(next.connects(to: first))
        #expect(!next.connects(to: missing))
        #expect(!missing.connects(to: first))
        #expect(!Point(elapsedMs: 60.1, frequencyHz: 438).connects(to: first))
    }

    @Test func displayOnlyVerifiedResponsesAndRevokeOnRemoval() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let rows = try vocalRows()
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let quiet = (0..<125).map { "[\($0 * 40),null]" }.joined(separator: ",")
        let control = rows[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        let silent = rows[3].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(quiet)]"#)
        let review = try preview([control, rows[1], silent], store)
        let undo = try review.confirm(in: store, allowingTracesFor: review.id)
        let disk = try Data(contentsOf: mixedFile)
        let vocals = vocalStore
        let ids = review.source.rows.map(\.id)
        let first = try RestoredVocalDetails(id: ids[0], history: store, vocals: vocals)
        #expect(first.isCurrent(in: store) && first.trials.count == 1)
        #expect(first.trials[0].trace?.count == 125 && first.trials[0].startHz == 440)
        #expect(first.trials[0].trace?.last?.elapsedMs == 4960 && first.trials[0].coverage == 1)
        let second = try RestoredVocalDetails(id: ids[1], history: store, vocals: vocals)
        #expect(second.trials[0].trace == nil && second.trials[0].targetHz != nil)
        let last = try RestoredVocalDetails(id: ids[2], history: store, vocals: vocals)
        #expect(last.trials.count == 3)
        #expect(last.trials.allSatisfy {
            $0.trace?.count == 125 && $0.frames == 0 && $0.outcome == .unmeasurable
                && $0.trace?.allSatisfy { $0.frequencyHz == nil } == true
        })
        #expect(try Data(contentsOf: mixedFile) == disk)
        try undo.confirm(in: store)
        #expect(!first.isCurrent(in: store) && !last.isCurrent(in: store))
        #expect(throws: ManualError.conflict) { try RestoredVocalDetails(id: ids[0], history: store, vocals: vocals) }
    }

    @Test func damagedVocalFileCannotOpenCachedDetails() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let review = try preview([vocalRows()[0]], store)
        _ = try review.confirm(in: store)
        let id = review.source.rows[0].id
        let vocals = vocalStore
        let details = try RestoredVocalDetails(id: id, history: store, vocals: vocals)
        let broken = Data("invalid".utf8)
        try broken.write(to: mixedFile)
        #expect(throws: ManualError.self) { try RestoredVocalDetails(id: id, history: store, vocals: vocals) }
        #expect(store.restoreError && !details.isCurrent(in: store))
        #expect(try Data(contentsOf: mixedFile) == broken)
    }

    @Test func cancelledVerificationDoesNotInvalidateIntactTraces() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let row = try vocalRows()[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        let review = try preview([row], store)
        _ = try review.confirm(in: store, allowingTracesFor: review.id)
        let disk = try Data(contentsOf: mixedFile)
        let token = try #require(store.webRestoreToken)
        let vocals = vocalStore
        let check = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            #expect(Task.isCancelled)
            return try WebExportReview(history: store, vocals: vocals).traceCount
        }
        let count = try await check.value
        #expect(count == 1)
        #expect(!store.restoreError && store.webRestoreToken == token)
        #expect(store.restoredSessions.map(\.source) == [row])
        #expect(try Data(contentsOf: mixedFile) == disk)
    }

    @Test func cancellationAfterSwapStillChecksAndRestoresPreimage() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let rows = try vocalRows()
        _ = try preview([rows[0]], store).confirm(in: store)
        let original = try Data(contentsOf: mixedFile)
        let token = try #require(store.webRestoreToken)
        let review = try preview(rows, store)
        store.afterFilePublication = {
            withUnsafeCurrentTask { $0?.cancel() }
            throw ManualError.invalid
        }
        let change = Task { @MainActor in
            _ = try review.confirm(in: store)
        }
        let result = await change.result
        guard case .failure(let error) = result else {
            Issue.record("Unexpected publication")
            return
        }
        #expect(change.isCancelled && (error as? ManualError) == .invalid)
        #expect(try Data(contentsOf: mixedFile) == original)
        #expect(store.webRestoreToken == token && !store.restoreError)
        #expect(store.restoredSessions.count == 1)
    }

    @Test func traceConsentIsSpecificToOnePreviewAndToExport() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let row = try vocalRows()[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        let first = try preview([row], store)
        let second = try preview([row], store)
        #expect(second.newTraces == 1)
        #expect(throws: ManualError.conflict) { try first.confirm(in: store) }
        #expect(throws: ManualError.conflict) { try second.confirm(in: store, allowingTracesFor: first.id) }
        #expect(!FileManager.default.fileExists(atPath: mixedFile.path))
        let undo = try second.confirm(in: store, allowingTracesFor: second.id)
        let duplicate = try preview([row], store)
        #expect(duplicate.additions == 0 && duplicate.newTraces == 0)
        let restarted = HistoryStore(root: root)
        let plan = try WebExportReview(history: restarted, vocals: vocalStore)
        #expect(plan.traceCount == 1)
        #expect(throws: ManualError.conflict) { try plan.data(history: restarted, vocals: vocalStore) }
        let data = try plan.data(history: restarted, vocals: vocalStore, includingTraces: true)
        #expect(try WebRestoreSource(bytes: data).rows[0].source == row)
        #expect(try restarted.manualRows().isEmpty)
        try undo.confirm(in: store)
        #expect(HistoryStore(root: root).restoredSessions.isEmpty)
        #expect(throws: ManualError.self) { try plan.data(history: restarted, vocals: vocalStore, includingTraces: true) }
    }

    @Test func canonicallyEquivalentNotesCannotOverwriteDifferentSourceBytes() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let row = try vocalRows()[0]
        let first = row.replacingOccurrences(of: #""notes":"""#, with: #""notes":"é""#)
        let other = first.replacingOccurrences(of: "é", with: "e\u{0301}")
        try #require(first == other && !first.utf8.elementsEqual(other.utf8))
        let review = try preview([first], store)
        _ = try review.confirm(in: store)
        let saved = try Data(contentsOf: mixedFile)
        let relaunched = HistoryStore(root: root)
        #expect(try preview([first], relaunched).duplicates == 1)
        #expect(throws: ManualError.conflict) { try preview([other], relaunched) }
        #expect(try Data(contentsOf: mixedFile) == saved)
        let export = try WebExportReview(history: relaunched, vocals: vocalStore)
        let bytes = try export.data(history: relaunched, vocals: vocalStore)
        let result = try WebRestoreSource(bytes: bytes)
        #expect(result.rows[0].source.utf8.elementsEqual(first.utf8))
        #expect(try relaunched.manualRows().isEmpty)
    }

    @Test func restoredCSVUsesWebColumnsAndKeepsTraceSamplesOutOfReports() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = vocalStore
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        var records = try vocalRows()
        records[0] = records[0].replacingOccurrences(of: "test-vocal-1", with: "-negative")
            .replacingOccurrences(of: #""notes":"""#, with: #""notes":"a,\"́}⚡️[,\t\n-2""#)
            .replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        let plan = try preview([fixture()] + records, store)
        _ = try plan.confirm(in: store, allowingTracesFor: plan.id)
        let intent = WebExportIntent()
        let ids = Set(store.restoredSessions.map(\.id))
        intent.begin(from: intent.scope, history: store, visible: ids)
        for id in ids { intent.set(id, enabled: true, in: intent.scope, history: store) }
        let selection = try #require(intent.selection)
        let sessions = try WebExportReview(history: store, vocals: vocals, selection: selection, format: .sessions)
        let trials = try WebExportReview(history: store, vocals: vocals, selection: selection, format: .trials)
        let report = try String(decoding: sessions.data(history: store, vocals: vocals), as: UTF8.self)
        let detail = try String(decoding: trials.data(history: store, vocals: vocals), as: UTF8.self)
        let common = "sessionId,module,startedAt,status,protocolId,protocolVersion,mode,feedback,volume,"
        #expect(report.hasPrefix(common + "endedAt,durationMs,protocol,"))
        #expect(report.components(separatedBy: "\r\n").count == 7)
        #expect(detail.components(separatedBy: "\r\n").count == 18)
        #expect(report.contains("capture,conditions"))
        #expect(report.range(of: #"a,\""́}⚡️[,\t\n-2"#, options: .literal) != nil)
        #expect(report.contains("⚡️") && report.contains("\"'-negative\""))
        #expect(detail.hasPrefix(common))
        #expect(detail.contains("\"'-negative-1\""))
        #expect(detail.contains("\"-100\"") && !detail.contains("\"'-100\""))
        #expect(!detail.contains("⚡️") && !detail.contains("conditions"))
        #expect(!detail.contains("trace") && !report.contains("trace"))
        #expect(!detail.contains(points) && !report.contains(points))
        #expect(try store.manualRows().isEmpty)
    }

    @Test func markdownUsesWebHalfTiesAndPreservesValuesJustBelowThem() {
        #expect(WebHistoryMarkdown.fixed(0.25, places: 1) == "0.3")
        #expect(WebHistoryMarkdown.fixed(0.25.nextDown, places: 1) == "0.2")
        #expect(WebHistoryMarkdown.fixed(440.125, places: 2) == "440.13")
        #expect(WebHistoryMarkdown.fixed(440.125.nextDown, places: 2) == "440.12")
    }

    @Test func restoredMarkdownKeepsWebGroupsAndTreatsNotesAsData() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let local = vocalStore
        var rows = try vocalRows()
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-paired-v2.txt")
        rows.append(try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines))
        let samples = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let controls = "\u{061C}\u{200E}\u{200F}\u{2028}\u{202E}\u{2067}"
        let notes = ##""notes":"# hidden\n<img src=x>\##(controls)""##
        rows[0] = rows[0].replacingOccurrences(of: #""notes":"""#, with: notes)
            .replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(samples)]"#)
        let plan = try preview([fixture()] + rows, store)
        _ = try plan.confirm(in: store, allowingTracesFor: plan.id)
        let ids = Set(store.restoredSessions.map(\.id))
        let before = try Data(contentsOf: mixedFile)
        let intent = WebExportIntent()
        intent.begin(from: intent.scope, history: store, visible: ids)
        for id in ids { intent.set(id, enabled: true, in: intent.scope, history: store) }
        func document(_ language: String) throws -> String {
            try intent.prepare(in: intent.scope, history: store, vocals: local, format: .markdown)
            let review = try #require(intent.review)
            let data = try intent.confirm(review, history: store, vocals: local, locale: Locale(identifier: language))
            #expect(try intent.confirm(review, history: store, vocals: local) == nil)
            return String(decoding: try #require(data), as: UTF8.self)
        }
        let report = try document("en")
        #expect(report.contains("7 / 20 / 0"))
        #expect(report.contains("Accuracy 60% (n=10)"))
        #expect(report.contains("440.00 Hz · ±25 cents · 500 ms · Guided 1/1 · Unassisted 1/2"))
        #expect(report.contains("assessment · unassisted · n=2"))
        #expect(report.contains("Pitch Matching · Unassisted · ±25 cents · 500 ms"))
        #expect(report.contains("Success / measurable / planned · 1 / 2 / 6"))
        #expect(report.contains("Coverage (%) · 0.0 / 0.0 / 100.0 (n=6)"))
        #expect(report.contains("Time to hold (ms) · — (n=0)"))
        #expect(report.contains(#"# hidden\n\u003cimg src=x\u003e"#))
        #expect(report.contains(#"\u061c\u200e\u200f\u2028\u202e\u2067"#))
        #expect(!report.contains(controls))
        #expect(!report.contains("<img") && !report.contains("\n# hidden"))
        #expect(!report.contains("test-vocal") && !report.contains("trace") && !report.contains(samples))
        let chinese = try document("zh-Hans")
        #expect(chinese.contains("正确率 60% (n=10)") && chinese.contains("实时指导 1/1 · 无辅助 1/2"))
        #expect(try Data(contentsOf: mixedFile) == before)
        #expect(try store.manualRows().isEmpty)
    }

    @Test func markdownSelectionNeverExpandsOrReusesCSVConsent() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let local = vocalStore
        let undo = try preview([fixture()] + vocalRows(), store).confirm(in: store)
        let intent = WebExportIntent()
        func prepare() throws {
            try intent.prepare(in: intent.scope, history: store, vocals: local, format: .markdown)
        }
        #expect(throws: ManualError.conflict) { try prepare() }
        let row = try #require(store.restoredSessions.first { !$0.isVocal })
        intent.begin(from: intent.scope, history: store, visible: [row.id])
        #expect(throws: ManualError.conflict) { try prepare() }
        intent.set(row.id, enabled: true, in: intent.scope, history: store)
        try intent.prepare(in: intent.scope, history: store, vocals: local, format: .sessions)
        let stale = try #require(intent.review)
        intent.dismiss(stale.id)
        try prepare()
        #expect(try intent.confirm(stale, history: store, vocals: local) == nil)
        let current = try #require(intent.review)
        let data = try intent.confirm(current, history: store, vocals: local)
        let report = String(decoding: try #require(data), as: UTF8.self)
        #expect(report.contains("1 / 10 / 0") && !report.contains("vocal-") && !report.contains("capture"))
        try prepare()
        let removed = try #require(intent.review)
        try undo.confirm(in: store)
        #expect(throws: ManualError.self) { try intent.confirm(removed, history: store, vocals: local) }
    }

    @Test func csvRequiresFreshFormatAndSelectionConsent() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = vocalStore
        let undo = try preview([fixture(), vocalRows()[0]], store).confirm(in: store)
        let intent = WebExportIntent()
        #expect(throws: ManualError.conflict) {
            try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .sessions)
        }
        let row = try #require(store.restoredSessions.first { !$0.isVocal })
        intent.begin(from: intent.scope, history: store)
        intent.set(row.id, enabled: true, in: intent.scope, history: store)
        #expect(throws: ManualError.conflict) {
            try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .trials)
        }
        intent.reset()
        intent.begin(from: intent.scope, history: store, visible: [row.id])
        #expect(throws: ManualError.conflict) {
            try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .trials)
        }
        #expect(intent.review == nil)
        intent.set(row.id, enabled: true, in: intent.scope, history: store)
        try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .sessions)
        let first = try #require(intent.review)
        intent.dismiss(first.id)
        try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .trials)
        let second = try #require(intent.review)
        #expect(try intent.confirm(first, history: store, vocals: vocals) == nil)
        let exported = try intent.confirm(second, history: store, vocals: vocals)
        let data = try #require(exported)
        let csv = String(decoding: data, as: UTF8.self)
        #expect(csv.components(separatedBy: "\r\n").count == 11)
        #expect(!csv.contains("test-vocal"))
        #expect(try intent.confirm(second, history: store, vocals: vocals) == nil)
        try intent.prepare(in: intent.scope, history: store, vocals: vocals, format: .trials)
        let stale = try #require(intent.review)
        try undo.confirm(in: store)
        #expect(throws: ManualError.self) { try intent.confirm(stale, history: store, vocals: vocals) }
    }

    @Test func restoredFiltersUseWebConditionsAndLocalStartDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        let source = try WebRestoreSource(bytes: backup([fixture()] + vocalRows()))
        let rows = source.rows
        func ids(_ filters: RestoredFilters) -> [String] {
            filters.rows(rows, calendar: calendar).map(\.id).sorted()
        }
        #expect(ids(.init()).count == 6)
        #expect(ids(.init(mode: .practice)).count == 5)
        #expect(ids(.init(mode: .assessment, feedback: "guided")).isEmpty)
        #expect(ids(.init(exercise: .matching, mode: .assessment, difficulty: "25")) == ["test-vocal-4"])
        #expect(ids(.init(feedback: "guided", difficulty: "25")) == ["test-vocal-2"])
        #expect(ids(.init(exercise: .control, difficulty: "steady")) == ["test-vocal-1"])
        #expect(ids(.init(exercise: .direction, feedback: "immediate", difficulty: "100")).count == 1)
        #expect(ids(.init(feedback: "delayed", difficulty: "steady")).isEmpty)

        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let next = start.addingTimeInterval(86400)
        #expect(ids(.init(from: start, through: start)).count == 5)
        #expect(ids(.init(from: next)).count == 1)
        let invalid = RestoredFilters(from: next, through: start)
        #expect(invalid.dates.isInvalid(in: calendar) && ids(invalid).isEmpty)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: -11 * 3600))
        #expect(ids(.init(through: start)).count == 5)

        let crossing = try fixture().replacingOccurrences(of: "2027-01-15T08:00:00.000Z",
                                                         with: "2026-01-01T10:00:00.000Z")
        let direction = try ExchangeRow(webSource: crossing)
        #expect(RestoredFilters(through: start).rows([.direction(direction)], calendar: calendar).count == 1)
    }

    @Test func protocolIDsMatchVerifiedSourceBytesAndIntersectOtherFilters() throws {
        let rows = try WebRestoreSource(bytes: backup([fixture()] + vocalRows())).rows
        let ids = Set(rows.map(HistoryProtocol.init))
        #expect(ids == [.direction, .control, .matching])
        for id in ids {
            let query = RestoredFilters(webProtocol: id)
            let results = query.rows(rows, calendar: .current)
            let expected = rows.filter { $0.source.contains(#""protocolId":"\#(id.rawValue)","protocolVersion":1"#) }
            #expect(query.active && !expected.isEmpty)
            #expect(results == expected)
        }
        #expect(RestoredFilters(webProtocol: .noWebID).rows(rows, calendar: .current).isEmpty)
        let conflict = RestoredFilters(exercise: .control, webProtocol: .matching)
        #expect(conflict.rows(rows, calendar: .current).isEmpty)
        let matching = RestoredFilters(webProtocol: .matching, mode: .assessment, feedback: "unassisted")
        #expect(matching.rows(rows, calendar: .current).map(\.id) == ["test-vocal-4"])
        let direction = try fixture()
        let control = try vocalRows()[0]
        let invalidDirection = direction.replacingOccurrences(of: "pitch-direction", with: "other")
        #expect(throws: ManualError.self) { try WebRestoreSource(bytes: backup([invalidDirection], version: 1)) }
        for invalid in [control.replacingOccurrences(of: "vocal-control", with: "vocal-matching"),
                        control.replacingOccurrences(of: #""protocolVersion":1"#, with: #""protocolVersion":2"#)] {
            #expect(throws: ManualError.self) { try WebRestoreSource(bytes: backup([direction, invalid])) }
        }
    }

    @Test func filteredSelectionNeverIncludesHiddenSessions() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = vocalStore
        _ = try preview([fixture(), vocalRows()[0]], store).confirm(in: store)
        let direction = try #require(store.restoredSessions.first { !$0.isVocal })
        let voice = try #require(store.restoredSessions.first { $0.isVocal })
        let intent = WebExportIntent()
        let owner = intent.scope
        try intent.prepare(in: owner, history: store, vocals: vocals)
        let all = try #require(intent.review)
        let editor = intent.filterScope
        #expect(intent.changeFilters(in: editor))
        let second = intent.scope
        #expect(second != owner && intent.review == nil)
        #expect(intent.changeFilters(in: editor))
        #expect(intent.scope != second)
        intent.begin(from: owner, history: store)
        #expect(intent.selection == nil)
        let filtered = RestoredFilters(webProtocol: .direction).rows(store.restoredSessions, calendar: .current)
        #expect(filtered == [direction])
        intent.begin(from: intent.scope, history: store, visible: Set(filtered.map(\.id)))
        let current = intent.scope
        #expect(!intent.changeFilters(in: editor))
        intent.set(voice.id, enabled: true, in: current, history: store)
        #expect(intent.selection?.ids.isEmpty == true)
        intent.set(direction.id, enabled: true, in: current, history: store)
        try intent.prepare(in: current, history: store, vocals: vocals)
        let plan = try #require(intent.review)
        #expect(plan.count == 1 && plan.vocalCount == 0)
        #expect(try intent.confirm(all, history: store, vocals: vocals) == nil)
        let exported = try intent.confirm(plan, history: store, vocals: vocals)
        let bytes = try #require(exported)
        let restored = try WebRestoreSource(bytes: bytes)
        #expect(restored.rows == [direction])
        var forged = try #require(intent.selection)
        intent.reset()
        #expect(!intent.changeFilters(in: editor))
        forged.ids.insert(voice.id)
        #expect(throws: ManualError.conflict) {
            try WebExportReview(history: store, vocals: vocals, selection: forged)
        }
    }

    @Test func reselectingIdenticalRowsCannotReviveOldBindingsOrConfirmations() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let local = vocalStore
        _ = try preview([fixture(), vocalRows()[0]], store).confirm(in: store)
        let direction = try #require(store.restoredSessions.first { !$0.isVocal })
        let voice = try #require(store.restoredSessions.first { $0.isVocal })
        let intent = WebExportIntent()
        func selectDirection() throws -> WebExportReview {
            intent.begin(from: intent.scope, history: store)
            intent.set(direction.id, enabled: true, in: intent.scope, history: store)
            try intent.prepare(in: intent.scope, history: store, vocals: local)
            return try #require(intent.review)
        }

        let old = try selectDirection()
        let prior = try #require(old.selection)
        intent.reset() // Cancel or leave the active scene.
        #expect(try intent.confirm(old, history: store, vocals: local) == nil)
        let current = try selectDirection()
        #expect(prior.ids == current.selection?.ids && prior.id != current.selection?.id)
        intent.set(voice.id, enabled: true, in: prior.id, history: store)
        intent.set(direction.id, enabled: false, in: prior.id, history: store)
        intent.dismiss(old.id)
        #expect(try intent.confirm(old, history: store, vocals: local) == nil)
        #expect(intent.selection == current.selection && intent.review?.id == current.id)
        let exported = try intent.confirm(current, history: store, vocals: local)
        let bytes = try #require(exported)
        #expect(try WebRestoreSource(bytes: bytes).rows == [direction])
        #expect(try intent.confirm(current, history: store, vocals: local) == nil)
    }

    @Test func changingScopeOrDismissingInvalidatesOnlyThatExport() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let local = vocalStore
        _ = try preview([fixture(), vocalRows()[0]], store).confirm(in: store)
        let row = try #require(store.restoredSessions.first)
        let intent = WebExportIntent()
        func prepare() throws -> WebExportReview {
            try intent.prepare(in: intent.scope, history: store, vocals: local)
            return try #require(intent.review)
        }
        let start = intent.scope
        let all = try prepare()
        intent.begin(from: start, history: store)
        #expect(try intent.confirm(all, history: store, vocals: local) == nil)
        intent.set(row.id, enabled: true, in: intent.scope, history: store)
        let selected = try prepare()
        intent.set(row.id, enabled: false, in: intent.scope, history: store)
        intent.set(row.id, enabled: true, in: intent.scope, history: store)
        #expect(try intent.confirm(selected, history: store, vocals: local) == nil)
        let cancelled = try prepare()
        intent.dismiss(cancelled.id)
        let retry = try prepare()
        #expect(try intent.confirm(cancelled, history: store, vocals: local) == nil)
        intent.reset()
        intent.begin(from: start, history: store)
        try intent.prepare(in: start, history: store, vocals: local)
        #expect(intent.selection == nil && intent.review == nil)
        let again = try prepare()
        #expect(try intent.confirm(retry, history: store, vocals: local) == nil)
        #expect(try intent.confirm(all, history: store, vocals: local) == nil)
        #expect(try intent.confirm(again, history: store, vocals: local) != nil)
    }

    @Test func selectAllMatchesExportsExactlyTheFilteredRowsInEveryFormat() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = vocalStore
        _ = try preview([fixture()] + vocalRows(), store).confirm(in: store)
        let original = try Data(contentsOf: mixedFile)
        let rows = store.restoredSessions
        let filtered = RestoredFilters(webProtocol: .matching).rows(rows, calendar: .current)
        let visible = Set(filtered.map(\.id))
        #expect(visible == ["test-vocal-2", "test-vocal-3", "test-vocal-4"])
        let intent = WebExportIntent()
        intent.begin(from: intent.scope, history: store, visible: visible)
        let empty = try #require(intent.selection)
        #expect(empty.ids.isEmpty)
        intent.set("test-vocal-2", enabled: true, in: empty.id, history: store)
        intent.toggleAll(in: empty, history: store)
        let partial = try #require(intent.selection)
        #expect(partial.ids == ["test-vocal-2"])
        intent.toggleAll(in: partial, history: store)
        let full = try #require(intent.selection)
        #expect(full.id != partial.id && full.ids == visible && intent.review == nil)
        intent.set("test-vocal-3", enabled: false, in: partial.id, history: store)
        try intent.prepare(in: partial.id, history: store, vocals: vocals)
        #expect(intent.review == nil && intent.selection == full)

        let ordered = rows.filter { visible.contains($0.id) }.sorted { $0.start > $1.start }
        let locale = Locale(identifier: "en")
        for format in [WebExportReview.Format.json, .sessions, .trials, .markdown] {
            try intent.prepare(in: full.id, history: store, vocals: vocals, format: format)
            let plan = try #require(intent.review)
            #expect(plan.count == 3 && plan.vocalCount == 3)
            intent.toggleAll(in: full, history: store)
            #expect(intent.selection == full)
            let result = try intent.confirm(plan, history: store, vocals: vocals, locale: locale)
            let bytes = try #require(result)
            switch format {
            case .json:
                #expect(try WebRestoreSource(bytes: bytes).rows == rows.filter { visible.contains($0.id) })
            case .sessions, .trials:
                #expect(try bytes == WebHistoryCSV.encode(ordered, trials: format == .trials))
            case .markdown:
                #expect(try bytes == WebHistoryMarkdown(locale: locale).encode(ordered))
            }
            #expect(try intent.confirm(plan, history: store, vocals: vocals) == nil)
        }
        intent.toggleAll(in: full, history: store)
        #expect(intent.selection?.ids.isEmpty == true && intent.scope != full.id)
        #expect(throws: ManualError.conflict) {
            try intent.prepare(in: intent.scope, history: store, vocals: vocals)
        }
        #expect(try Data(contentsOf: mixedFile) == original)
    }

    @Test func bulkSelectionRejectsExpiredScopesAndStillRequiresTraceConsent() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = vocalStore
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let traced = try vocalRows()[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        let plan = try preview([fixture(), traced], store)
        let undo = try plan.confirm(in: store, allowingTracesFor: plan.id)
        let ids = Set(store.restoredSessions.map(\.id))
        let intent = WebExportIntent()
        func start(_ visible: Set<String>?) throws -> WebExportSelection {
            intent.reset()
            intent.begin(from: intent.scope, history: store, visible: visible)
            return try #require(intent.selection)
        }
        for invalid in [nil, Set<String>(), ids.union(["missing"])] {
            let empty = try start(invalid)
            intent.toggleAll(in: empty, history: store)
            #expect(intent.selection == empty)
        }
        let old = try start(ids)
        let current = try start(ids)
        intent.toggleAll(in: old, history: store)
        #expect(intent.selection == current)
        intent.toggleAll(in: current, history: store)
        try intent.prepare(in: intent.scope, history: store, vocals: vocals)
        let export = try #require(intent.review)
        #expect(export.traceCount == 1 && export.count == 2)
        #expect(throws: ManualError.conflict) { try export.data(history: store, vocals: vocals) }
        intent.dismiss(export.id)
        let selected = try #require(intent.selection)
        intent.toggleAll(in: selected, history: store)
        let cleared = try #require(intent.selection)
        intent.toggleAll(in: cleared, history: store)
        #expect(try intent.confirm(export, history: store, vocals: vocals) == nil)
        let stale = try start(ids)
        try undo.confirm(in: store)
        intent.toggleAll(in: stale, history: store)
        #expect(intent.selection == stale && intent.review == nil)
    }

    @Test func selectionNeverExpandsAndRechecksEvenExcludedRows() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let direction = try fixture()
        let vocals = try vocalRows()
        let readings = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let traced = vocals[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(readings)]"#)
        let source = try preview([direction, traced, vocals[1]], store)
        _ = try source.confirm(in: store, allowingTracesFor: source.id)
        let archive = store.restoredSessions
        let first = try #require(archive.first { !$0.isVocal })
        let second = try #require(archive.first { $0.traceCount == 1 })
        let excluded = try #require(archive.first { $0.source == vocals[1] })
        let token = try #require(store.webRestoreToken)
        var selection = WebExportSelection(token: token, revision: store.restoreRevision)
        let local = vocalStore
        func plan() throws -> WebExportReview {
            try WebExportReview(history: store, vocals: local, selection: selection)
        }
        #expect(throws: ManualError.conflict) { try plan() }
        selection.ids = [first.id, "absent"]
        #expect(throws: ManualError.conflict) { try plan() }
        selection.ids = [first.id]
        let one = try plan()
        #expect(one.count == 1 && one.vocalCount == 0 && one.traceCount == 0)
        let bytes = try one.data(history: store, vocals: local)
        let single = try WebRestoreSource(bytes: bytes)
        #expect(single.rows == [first] && single.inspection.format == .historyV1)
        #expect(single.inspection.preferences == nil)
        selection.ids.insert(second.id)
        let mixed = try plan()
        #expect(mixed.count == 2 && mixed.vocalCount == 1 && mixed.traceCount == 1)
        #expect(throws: ManualError.conflict) { try mixed.data(history: store, vocals: local) }
        let data = try mixed.data(history: store, vocals: local, includingTraces: true)
        let parsed = try WebRestoreSource(bytes: data)
        #expect(parsed.rows == archive.filter { selection.ids.contains($0.id) })
        #expect(parsed.inspection.format == .historyV2 && parsed.inspection.preferences == nil)
        #expect(store.restoredSessions == archive && local.visibleSummaries.isEmpty)
        #expect(try store.manualRows().isEmpty)
        try WebRestoreRemoval(session: excluded, history: store).confirm(in: store)
        #expect(throws: ManualError.conflict) { try plan() }
        #expect(throws: ManualError.conflict) { try one.data(history: store, vocals: local) }
        #expect(throws: ManualError.conflict) {
            try mixed.data(history: store, vocals: local, includingTraces: true)
        }
        selection = WebExportSelection(token: UUID(), revision: store.restoreRevision, ids: [first.id])
        #expect(throws: ManualError.conflict) { try plan() }
    }

    @Test func mixedRestoreRetainsOriginalTrialsAcrossRelaunchAndReexport() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let first = try fixture()
        let original = try preview([first], store)
        _ = try original.confirm(in: store)
        let prior = try Data(contentsOf: file)
        let second = first.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let rows = try [first, second] + vocalRows()
        let review = try preview(rows, store)
        #expect(review.duplicates == 1 && review.additions == rows.count - 1)
        #expect(!FileManager.default.fileExists(atPath: mixedFile.path))
        _ = try review.confirm(in: store)
        let mixed = try Data(contentsOf: mixedFile)
        #expect(try Data(contentsOf: file) == prior)
        #expect(throws: ManualError.self) { try DirectionExchange.decode(mixed) }
        #expect(throws: ManualError.self) { try WebRestoreSource(bytes: mixed) }
        let rebooted = HistoryStore(root: root)
        #expect(try preview(rows, rebooted).additions == 0)
        #expect(rebooted.entries.isEmpty && rebooted.sharedHistory.isEmpty && vocalStore.summaries.isEmpty)
        #expect(try rebooted.transferRows(.exchange).isEmpty)
        #expect(try rebooted.transferRows(.apple).isEmpty)
        let export = try WebExportReview(history: rebooted, vocals: vocalStore)
        let payload = try export.data(history: rebooted, vocals: vocalStore)
        let roundTrip = try WebRestoreSource(bytes: payload)
        #expect(roundTrip.inspection.preferences == nil && roundTrip.inspection.format == .historyV2)
        #expect(roundTrip.rows.map(\.source).sorted() == rows.sorted())
        let firstVocal = rebooted.restoredSessions.first(where: \.isVocal)
        let vocal = try #require(firstVocal)
        try WebRestoreRemoval(session: vocal, history: rebooted).confirm(in: rebooted)
        #expect(throws: ManualError.conflict) { try export.data(history: rebooted, vocals: vocalStore) }
        #expect(try preview(rows, rebooted).additions == 1)
        let direction = try #require(rebooted.restoredWeb.first { $0.source == second })
        try WebRestoreRemoval(row: direction, history: rebooted).confirm(in: rebooted)
        #expect(try Data(contentsOf: file) == prior)
        #expect(try preview(rows, HistoryStore(root: root)).additions == 2)
    }

    @Test func restoredVocalsRejectConflictingIncomingDirectionAndNativeAliases() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let direction = try ExchangeRow(webSource: fixture())
        let id = try #require(UUID(uuidString: direction.id))
        let entry = try #require(HistoryEntry(id: id, completedAt: direction.completedAt,
                                             mode: .practice, level: 100, correct: 6))
        let pending = try DirectionImportReview(rows: [direction], history: store)
        let alias = id.uuidString.lowercased().replacingOccurrences(of: "-", with: "")
        let records = try vocalRows()
        let first = try #require(records.first)
        let source = first.replacingOccurrences(of: "test-vocal-1", with: alias)
        _ = try preview([source], store).confirm(in: store)
        let prior = try Data(contentsOf: mixedFile)
        #expect(throws: ManualError.conflict) { try pending.confirm(history: store) }
        #expect(throws: ManualError.conflict) { try DirectionImportReview(rows: [direction], history: store) }
        #expect(throws: ManualError.conflict) { try store.importManual([entry], expected: []) }
        #expect(store.sharedHistory.isEmpty && store.entries.isEmpty)
        #expect(try store.transferRows(.exchange).isEmpty)
        #expect(try Data(contentsOf: mixedFile) == prior)
    }

    @Test func rollbackToOlderBuildCannotHideAnOverlappingSourceByOverwritingIt() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let first = try fixture()
        _ = try preview([first] + vocalRows(), store).confirm(in: store)
        let mixed = try Data(contentsOf: mixedFile)
        let legacy = try DirectionExchange.encode([ExchangeRow(webSource: first)], archive: .restored)
        try legacy.write(to: file, options: .atomic)
        let restarted = HistoryStore(root: root)
        #expect(restarted.restoreError && restarted.webRestoreToken == nil)
        #expect(restarted.restoredSessions.isEmpty)
        #expect(try Data(contentsOf: file) == legacy)
        #expect(try Data(contentsOf: mixedFile) == mixed)
        let row = try ExchangeRow(webSource: first)
        try restarted.validateTransfer([row], incoming: false)
        #expect(throws: ManualError.conflict) { try restarted.validateTransfer([row]) }
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func changedMixedArchiveRollsBackDirectionPublication() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let first = try fixture()
        _ = try preview([first], store).confirm(in: store)
        _ = try preview(vocalRows(), store).confirm(in: store)
        let prior = try Data(contentsOf: file)
        let second = first.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let plan = try preview([second], store)
        let replacement = try WebSessionFile.encode([])
        let other = mixedFile
        store.afterFilePublication = { try replacement.write(to: other, options: .atomic) }
        #expect(throws: ManualError.conflict) { try plan.confirm(in: store) }
        #expect(store.restoreError && store.webRestoreToken == nil && store.restoredSessions.isEmpty)
        #expect(try Data(contentsOf: mixedFile) == replacement)
        #expect(try Data(contentsOf: file) == prior)
    }

    @Test(arguments: [true, false])
    func changeToOtherArchiveRollsBackMixedPublication(damaged: Bool) throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let first = try fixture()
        _ = try preview([first], store).confirm(in: store)
        let vocals = try vocalRows()
        _ = try preview([try #require(vocals.first)], store).confirm(in: store)
        let prior = try Data(contentsOf: mixedFile)
        let plan = try preview(vocals, store)
        let alternate = try DirectionExchange.encode([], archive: .restored)
        let replacement = damaged ? Data("bad".utf8) : alternate
        let other = file
        store.afterFilePublication = { try replacement.write(to: other, options: .atomic) }
        #expect(throws: (any Error).self) { try plan.confirm(in: store) }
        #expect(store.restoreError && store.webRestoreToken == nil && store.restoredSessions.isEmpty)
        #expect(try Data(contentsOf: file) == replacement)
        #expect(try Data(contentsOf: mixedFile) == prior)
    }
    #endif

    @Test func mixedRestoreConflictsRollbackUndoAndDiskInvalidation() throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let vocals = try vocalRows()
        let first = try #require(vocals.first)
        let undo = try preview([first], store).confirm(in: store)
        let original = try Data(contentsOf: mixedFile)
        let altered = first.replacingOccurrences(of: "test-vocal-1", with: "test-vocal-2")
        #expect(throws: ManualError.conflict) { try preview([altered] + vocals.dropFirst(), store) }
        let incoming = try preview(vocals, store)
        store.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try incoming.confirm(in: store) }
        #expect(try Data(contentsOf: mixedFile) == original)
        #expect(store.restoredSessions.count == 1 && !store.restoreError)
        store.afterFilePublication = nil
        try undo.confirm(in: store)
        #expect(HistoryStore(root: root).restoredSessions.isEmpty)
        #expect(throws: ManualError.conflict) { try incoming.confirm(in: store) }
        _ = try preview(vocals, store).confirm(in: store)
        let review = try WebExportReview(history: store, vocals: vocalStore)
        try original.write(to: mixedFile, options: .atomic)
        #expect(throws: ManualError.conflict) { try review.data(history: store, vocals: vocalStore) }
        #expect(store.restoredSessions.isEmpty && store.webRestoreToken == nil && store.restoreError)
        #expect(try Data(contentsOf: mixedFile) == original)
        let damaged = Data("{}".utf8)
        try damaged.write(to: mixedFile, options: .atomic)
        let broken = HistoryStore(root: root)
        #expect(broken.restoreError && broken.webRestoreToken == nil)
        #expect(try Data(contentsOf: mixedFile) == damaged)
    }

    private func preview(_ rows: [String], _ history: HistoryStore) throws -> WebRestoreReview {
        try WebRestoreReview(source: WebRestoreSource(bytes: backup(rows)), history: history,
                             token: #require(history.webRestoreToken), vocals: vocalStore)
    }

    @Test func reviewedCopySurvivesRestartWithoutJoiningAnyTransferOrApplyingPreferences() async throws {
        defer { cleanup() }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let picked = root.appending(path: "selected.json")
        let row = try fixture()
        try backup([row], version: 1).write(to: picked)
        let source = try await WebRestoreSource.read(picked)
        try Data("{}".utf8).write(to: picked, options: .atomic)
        let suite = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        preferences.set(0.2, forKey: "volume")
        let history = HistoryStore(root: root, defaults: preferences)
        let review = try WebRestoreReview(source: source, history: history, token: #require(history.webRestoreToken), vocals: vocalStore)
        #expect(review.additions == 1 && review.duplicates == 0)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        _ = try review.confirm(in: history)
        let snapshot = try Data(contentsOf: file)
        #expect(throws: ManualError.invalid) { try DirectionExchange.decode(snapshot) }
        #expect(try Data(contentsOf: picked) == Data("{}".utf8))
        let next = HistoryStore(root: root, defaults: preferences)
        #expect(next.restoredWeb.map(\.source) == [row])
        #expect(next.entries.isEmpty && next.sharedHistory.isEmpty)
        #expect(try next.transferRows(.apple).isEmpty)
        #expect(try next.transferRows(.exchange).isEmpty)
        #expect(preferences.double(forKey: "volume") == 0.2)
        let again = try preview([row], next)
        #expect(again.additions == 0 && again.duplicates == 1)
        #expect(throws: ManualError.conflict) { try again.confirm(in: next) }
        #expect(try Data(contentsOf: file) == snapshot)
    }

    @Test func undoAndRemovalNeverEraseAnUnreviewedChange() throws {
        defer { cleanup() }
        let first = try fixture()
        let second = first.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let store = HistoryStore(root: root)
        let stale = try preview([second], store)
        let undoFirst = try preview([first], store).confirm(in: store)
        #expect(throws: ManualError.conflict) { try stale.confirm(in: store) }
        #expect(!store.restoreError && store.webRestoreToken != nil)
        let plan = try preview([first, second], store)
        #expect(plan.additions == 1 && plan.duplicates == 1)
        let undo = try plan.confirm(in: store)
        #expect(throws: ManualError.conflict) { try undoFirst.confirm(in: store) }
        #expect(store.restoredWeb.count == 2)
        try undo.confirm(in: store)
        let restarted = HistoryStore(root: root)
        #expect(restarted.restoredWeb.map(\.source) == [first])
        let copy = try #require(restarted.restoredWeb.first)
        try WebRestoreRemoval(row: copy, history: restarted).confirm(in: restarted)
        #expect(HistoryStore(root: root).restoredWeb.isEmpty)
    }

    @Test func oldUndoAndPreviewStayStaleEvenAfterIdenticalContentReturns() throws {
        defer { cleanup() }
        let row = try fixture()
        let other = row.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let store = HistoryStore(root: root)
        let undo = try preview([row], store).confirm(in: store)
        let oldPlan = try preview([other], store)
        let original = try #require(store.restoredWeb.first)
        try WebRestoreRemoval(row: original, history: store).confirm(in: store)
        _ = try preview([row], store).confirm(in: store)
        #expect(throws: ManualError.conflict) { try undo.confirm(in: store) }
        #expect(throws: ManualError.conflict) { try oldPlan.confirm(in: store) }
        #expect(HistoryStore(root: root).restoredWeb == [original])
    }

    @Test func sharedDuplicatesDoNotConsumeTheLocalArchiveBudget() throws {
        defer { cleanup() }
        let source = try fixture()
        func row(_ i: Int) -> String {
            source.replacingOccurrences(of: "c6ab3821", with: String(format: "%08x", i))
        }
        let store = HistoryStore(root: root)
        let sample = try ExchangeRow(webSource: source)
        let perEntry = try DirectionExchange.encode([sample]).count
        let half = DirectionExchange.limit / (perEntry * 2) + 12
        let first = (0..<half).map(row)
        let shared = (half..<(2 * half)).map(row)
        _ = try preview(first, store).confirm(in: store)
        let rows = try shared.map { try ExchangeRow(webSource: $0) }
        try DirectionImportReview(rows: rows, history: store).confirm(history: store)
        #expect(throws: ManualError.tooLarge) { try DirectionExchange.encode(store.restoredWeb + rows) }
        let plan = try preview(shared + [row(2 * half)], store)
        #expect(plan.duplicates == half && plan.additions == 1)
        _ = try plan.confirm(in: store)
        #expect(store.restoredWeb.count == half + 1)
    }

    @Test func rejectConflictsAndMixedOrMalformedDocumentsAsAUnit() throws {
        defer { cleanup() }
        let first = try fixture()
        let second = first.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let alias = first.replacingOccurrences(of: "c6ab3821", with: "C6Ab3821")
        let store = HistoryStore(root: root)
        _ = try preview([first], store).confirm(in: store)
        let prior = try Data(contentsOf: file)
        #expect(throws: ManualError.conflict) { try preview([second, alias], store) }
        let export = #"{"exportVersion":1,"schemaVersion":1,"appVersion":"1","exportedAt":"2026-12-25T12:00:00.123Z","skipped":0,"sessions":[\#(first)]}"#
        let portable = try WebRestoreSource(bytes: Data(export.utf8))
        #expect(portable.rows.map(\.source) == [first])
        #expect(portable.inspection.preferences == nil)
        for data in [
            backup([]), backup([first, first]), backup([first, alias]), backup([second, #"{"schemaVersion":2}"#]),
            backup([second, first.replacingOccurrences(of: "completed", with: "incomplete")]),
            backup([first], version: 3), Data(export.replacingOccurrences(of: "skipped\":0", with: "skipped\":1").utf8), Data(repeating: 32, count: 950_001)
        ] {
            #expect(throws: ManualError.self) { try WebRestoreSource(bytes: data) }
        }
        #expect(try Data(contentsOf: file) == prior)
    }

    @Test func boundOrChangingCloudCannotRestoreOrInheritConsent() throws {
        defer { cleanup() }
        let suite = UUID().uuidString
        let isolated = try #require(UserDefaults(suiteName: suite))
        defer { isolated.removePersistentDomain(forName: suite) }
        let cloud = OfflineCloud()
        isolated.set("fixture", forKey: HistoryStore.CloudEnvironment.development.consentKey)
        let store = HistoryStore(root: root, cloud: cloud, defaults: isolated)
        #expect(store.webRestoreToken == nil)
        store.disable()
        let ready = try preview([fixture()], store)
        store.enable()
        #expect(store.webRestoreToken == nil)
        #expect(throws: ManualError.conflict) { try ready.confirm(in: store) }
        store.disable()
        #expect(throws: ManualError.conflict) { try ready.confirm(in: store) }
        #expect(cloud.calls == 0 && !FileManager.default.fileExists(atPath: file.path))
    }

    @Test func privateAndSharedIDsAreRecheckedAtConfirmation() throws {
        defer { cleanup() }
        let row = try fixture()
        let suite = UUID().uuidString
        let isolated = try #require(UserDefaults(suiteName: suite))
        defer { isolated.removePersistentDomain(forName: suite) }
        let store = HistoryStore(root: root, defaults: isolated)
        let plan = try preview([row], store)
        store.disable()
        #expect(throws: ManualError.conflict) { try plan.confirm(in: store) }
        let ready = try preview([row], store)
        let web = try ExchangeRow(webSource: row)
        for name in ["pending-fixture", "cache-fixture"] {
            let folder = root.appending(path: name)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data("private".utf8).write(to: folder.appending(path: web.id + ".json"))
            #expect(throws: ManualError.conflict) { try ready.confirm(in: store) }
            #expect(!store.restoreError && store.webRestoreToken != nil)
            try FileManager.default.removeItem(at: folder)
        }
        try DirectionImportReview(rows: [web], history: store).confirm(history: store)
        #expect(throws: ManualError.conflict) { try ready.confirm(in: store) }
        #expect(try preview([row], store).duplicates == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(store.sharedHistory == [web])
    }

    @Test(arguments: [false, true], [false, true])
    func externalReplacementRevokesVisibleCopiesAndActionsInTheSameStore(damaged: Bool, removing: Bool) throws {
        defer { cleanup() }
        let row = try fixture()
        let other = row.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let shared = try ExchangeRow(webSource: row.replacingOccurrences(of: "c6ab3821", with: "e6ab3821"))
        let replacement = try DirectionExchange.encode([ExchangeRow(webSource: other)], archive: .restored)
        let changed = damaged ? Data("damaged".utf8) : replacement
        let store = HistoryStore(root: root)
        let (round, signal) = try PracticePlaybackTests.completed(scope: store.answerScope)
        let completed = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(store.record(round, id: signal.id, at: completed, playback: signal))
        try DirectionImportReview(rows: [shared], history: store).confirm(history: store)
        _ = try preview([row], store).confirm(in: store)
        let existing = try #require(store.restoredWeb.first)
        let transfers = try store.transferRows(.exchange)
        let native = store.entries
        let oldBytes = try Data(contentsOf: file)
        let removal = try WebRestoreRemoval(row: existing, history: store)
        let addition = try preview([other], store)
        try changed.write(to: file, options: .atomic)
        if removing {
            #expect(throws: ManualError.self) { try removal.confirm(in: store) }
        } else {
            #expect(throws: ManualError.self) { try addition.confirm(in: store) }
        }
        // These drive the History link, local list, open detail and pending actions.
        #expect(store.restoreError && store.webRestoreToken == nil)
        #expect(store.restoredWeb.isEmpty)
        #expect(throws: ManualError.conflict) { try removal.confirm(in: store) }
        #expect(throws: ManualError.conflict) { try addition.confirm(in: store) }
        #expect(throws: ManualError.conflict) { try WebRestoreRemoval(row: existing, history: store) }
        #expect(try Data(contentsOf: file) == changed)
        #expect(store.entries == native && store.sharedHistory == [shared])
        #expect(try store.transferRows(.exchange) == transfers)
        try oldBytes.write(to: file, options: .atomic)
        #expect(store.restoreError && store.webRestoreToken == nil && store.restoredWeb.isEmpty)
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test func independentReplacementKeepsRecoveryBytesWithoutDisablingTransfers() throws {
        defer { cleanup() }
        let row = try fixture()
        let next = row.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let store = HistoryStore(root: root)
        _ = try preview([row], store).confirm(in: store)
        let original = try Data(contentsOf: file)
        let destination = file
        let independent = Data("changed".utf8)
        let plan = try preview([next], store)
        store.afterFilePublication = { try independent.write(to: destination, options: .atomic) }
        #expect(throws: ManualError.uncertain) { try plan.confirm(in: store) }
        #expect(store.restoreError && store.restoredWeb.isEmpty && store.webRestoreToken == nil)
        #expect(!store.exchangeError)
        #expect(try store.transferRows(.exchange).isEmpty)
        #expect(try Data(contentsOf: file) == independent)
        let folder = file.deletingLastPathComponent()
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let recovery = try #require(names.first { $0.hasPrefix(".direction-") })
        #expect(try Data(contentsOf: folder.appending(path: recovery)) == original)
    }
    #endif

    @Test func failedReadbackRestoresPriorBytesAndExternalDamageIsNeverReplaced() throws {
        defer { cleanup() }
        let row = try fixture()
        let second = row.replacingOccurrences(of: "c6ab3821", with: "d6ab3821")
        let history = HistoryStore(root: root)
        _ = try preview([row], history).confirm(in: history)
        let bytes = try Data(contentsOf: file)
        let addition = try preview([second], history)
        #if DEBUG && targetEnvironment(simulator)
        history.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try addition.confirm(in: history) }
        #expect(try Data(contentsOf: file) == bytes)
        #expect(!history.restoreError && history.webRestoreToken != nil)
        #expect(history.restoredWeb.map(\.source) == [row])
        history.afterFilePublication = nil
        #endif
        let malformed = Data("damaged".utf8)
        try malformed.write(to: file, options: .atomic)
        #expect(throws: ManualError.self) { try addition.confirm(in: history) }
        #expect(history.restoreError && history.webRestoreToken == nil && history.restoredWeb.isEmpty)
        let restarted = HistoryStore(root: root)
        #expect(restarted.restoreError && restarted.webRestoreToken == nil)
        #expect(try Data(contentsOf: file) == malformed)
    }
}
