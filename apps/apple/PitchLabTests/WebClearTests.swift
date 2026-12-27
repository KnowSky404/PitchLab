#if DEBUG && targetEnvironment(simulator)
import Foundation
import Testing
@testable import PitchLab

@MainActor
struct WebClearTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var folder: URL { root.appending(path: "manual") }
    private var legacy: URL { folder.appending(path: DirectionExchange.Archive.restored.filename) }
    private var mixed: URL { folder.appending(path: WebSessionFile.name) }
    private var vocals: VocalHistory { VocalHistory(folder: root.appending(path: "voice")) }
    private let practiceID = "c6ab3821-800f-4486-8d75-ffab47cc06de"
    private func clean() { try? FileManager.default.removeItem(at: root) }

    private func practice(_ id: String) throws -> ExchangeRow {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        let rows = try DirectionExchange.decode(Data(contentsOf: url))
        let source = try #require(rows.first { $0.isWeb }).source
        return try ExchangeRow(webSource: source.replacingOccurrences(of: practiceID, with: id))
    }

    private func seed(traced: Bool = false) throws -> HistoryStore {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let wire = try DirectionExchangeTests().assessment(increases: 10, replays: 0)
        let exam = try #require(try DirectionExchange.decode(wire).first)
        let practice = try practice("Q.alpha")
        let old = try DirectionExchange.encode([practice, exam], archive: .restored)
        try old.write(to: legacy)
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appending(path: "Fixtures/web-vocal-v2.txt")
        var rows = try String(contentsOf: fixture, encoding: .utf8).split(separator: "\n").map(String.init)
        if traced {
            let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
            rows[0] = rows[0].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        }
        var sessions = try rows.map { WebSession.vocal(try WebVocalInspection($0), $0) }
        let other = exam.source.replacingOccurrences(of: #""sessionId":"a""#, with: #""sessionId":"A""#)
            .replacingOccurrences(of: #""trialId":"a-"#, with: #""trialId":"A-"#)
        sessions += [.direction(try ExchangeRow(webSource: other)), .direction(try self.practice(practiceID)),
                     .direction(try self.practice("q.alpha"))]
        try WebSessionFile.encode(sessions).write(to: mixed)
        return HistoryStore(root: root)
    }

    @Test(arguments: [WebRestoreArchive.direction, .sessions])
    func categoriesStayWithinOnePhysicalArchive(_ source: WebRestoreArchive) throws {
        defer { clean() }
        let voice = vocals
        var history = try seed(traced: true)
        let sibling = source == .direction ? mixed : legacy
        let saved = try Data(contentsOf: sibling)
        let cases: [(WebClearGroup, Set<String>, Int)] = source == .direction
            ? [(.practice, ["Q.alpha"], 10), (.assessment, ["a"], 20)]
            : [(.practice, ["q.alpha", practiceID.uppercased()], 20), (.assessment, ["A"], 20),
               (.guided, ["test-vocal-2"], 1), (.delayed, ["test-vocal-3"], 1),
               (.unassisted, ["test-vocal-4"], 3), (.control, ["test-vocal-1", "test-vocal-boundary"], 2)]
        for (group, keys, trials) in cases {
            let expected = history.sessions(in: source).filter { !keys.contains($0.id) }
            let plan = try history.reviewClear(.web(source, group), vocals: voice)
            #expect(plan.scope.webKeys == keys)
            #expect(plan.scope.removedScores == keys.count)
            #expect(plan.scope.trials == trials)
            #expect(plan.scope.traces == (group == .control ? 1 : 0))
            #expect(plan.scope.answerSets == (group == .practice || group == .assessment ? keys.count : 0))
            try plan.confirm(history: history, vocals: voice)
            #expect(throws: ClearIssue.changed) { try plan.confirm(history: history, vocals: voice) }
            history = HistoryStore(root: root)
            #expect(!history.restoreError)
            #expect(history.sessions(in: source) == expected)
            #expect(try Data(contentsOf: sibling) == saved)
            #expect(throws: ClearIssue.empty) { try history.reviewClear(.web(source, group), vocals: voice) }
        }
        #expect(history.sessions(in: source).isEmpty)
    }

    @Test func revokeSelectionUndoPickerAndOldConfirmations() throws {
        defer { clean() }
        let history = try seed(), voice = vocals
        let before = try Data(contentsOf: mixed)
        let category = ClearCategory.web(.sessions, .guided)
        let canceled = try history.reviewClear(category, vocals: voice)
        canceled.cancel()
        let stale = try history.reviewClear(category, vocals: voice)
        #expect(throws: ClearIssue.changed) { try canceled.confirm(history: history, vocals: voice) }
        history.suspend()
        #expect(throws: ClearIssue.changed) { try stale.confirm(history: history, vocals: voice) }
        let blocked = try history.reviewClear(category, vocals: voice)
        try withExtendedLifetime(history.beginWebExport()) {
            #expect(throws: ClearIssue.busy) { try blocked.confirm(history: history, vocals: voice) }
            #expect(throws: ClearIssue.busy) { try history.reviewClear(category, vocals: voice) }
        }
        #expect(try Data(contentsOf: mixed) == before)
        let intent = WebExportIntent()
        intent.begin(from: intent.scope, history: history)
        intent.set("test-vocal-2", enabled: true, in: intent.scope, history: history)
        let previous = try #require(intent.selection)
        try intent.prepare(in: intent.scope, history: history, vocals: voice)
        let export = try #require(intent.review)
        let single = try WebRestoreRemoval(session: #require(history.restoredSessions.first), history: history)
        let plan = try history.reviewClear(category, vocals: voice)
        let other = try history.reviewClear(.web(.direction, .practice), vocals: voice)
        try plan.confirm(history: history, vocals: voice)
        #expect(!previous.isCurrent(in: history))
        #expect(throws: ManualError.conflict) { try intent.confirm(export, history: history, vocals: voice) }
        #expect(throws: ManualError.conflict) { try single.confirm(in: history) }
        #expect(throws: ClearIssue.changed) { try other.confirm(history: history, vocals: voice) }
        let next = try WebRestoreRemoval(session: #require(history.restoredSessions.first), history: history)
        try next.confirm(in: history)
        #expect(history.restoredSessions.count == 8)
    }


    @Test(arguments: ["same-target", "same-sibling", "corrupt", "link", "hard-link", "oversize", "pending", "cache", "exchange", "duplicate"])
    func staleOrOverlappingSnapshotsCannotBeCleared(_ fault: String) throws {
        defer { clean() }
        let history = try seed(), voice = vocals
        let plan = try history.reviewClear(.web(.sessions, .practice), vocals: voice)
        let manager = FileManager.default
        let before = try Data(contentsOf: mixed)
        let original = try Data(contentsOf: legacy)
        switch fault {
        case "same-sibling": try original.write(to: legacy, options: .atomic)
        case "same-target": try before.write(to: mixed, options: .atomic)
        case "corrupt": try Data("{}".utf8).write(to: mixed)
        case "link":
            let alias = folder.appending(path: "alias")
            try manager.moveItem(at: mixed, to: alias)
            try manager.createSymbolicLink(at: mixed, withDestinationURL: alias)
        case "hard-link": try manager.linkItem(at: mixed, to: folder.appending(path: "alias"))
        case "oversize": try Data(repeating: 32, count: DirectionExchange.limit + 1).write(to: legacy)
        case "pending", "cache":
            let folder = root.appending(path: fault + "-synthetic")
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appending(path: practiceID.replacingOccurrences(of: "-", with: "") + ".json"))
        case "exchange":
            try DirectionExchange.encode([practice("q.alpha")]).write(to: folder.appending(path: DirectionExchange.filename))
        default:
            let duplicate = try practice(practiceID.replacingOccurrences(of: "-", with: ""))
            try DirectionExchange.encode([duplicate], archive: .restored).write(to: legacy)
            #expect(HistoryStore(root: root).restoreError)
        }
        let target = try Data(contentsOf: mixed), sibling = try Data(contentsOf: legacy)
        #expect(throws: (any Error).self) { try plan.confirm(history: history, vocals: voice) }
        #expect(try Data(contentsOf: mixed) == target)
        #expect(try Data(contentsOf: legacy) == sibling)
        if ["corrupt", "link", "hard-link", "oversize", "duplicate"].contains(fault) {
            #expect(history.restoreError && history.restoredSessions.isEmpty)
        }
    }

    @Test(arguments: ["readback", "sibling", "target", "cancel", "revision"])
    func detectChangesDuringSwapAndNeverOverwriteAnotherWriter(_ fault: String) throws {
        defer { clean() }
        let history = try seed(), voice = vocals
        let original = try Data(contentsOf: mixed)
        let retained = try Data(contentsOf: legacy)
        let plan = try history.reviewClear(.web(.sessions, .unassisted), vocals: voice)
        let foreign = try WebSessionFile.encode([])
        history.afterFilePublication = {
            switch fault {
            case "sibling": try retained.write(to: self.legacy, options: .atomic)
            case "target": try foreign.write(to: self.mixed, options: .atomic)
            case "revision": history.suspend()
            case "cancel": throw CancellationError()
            default: throw ManualError.invalid
            }
        }
        #expect(throws: (any Error).self) { try plan.confirm(history: history, vocals: voice) }
        #expect(try Data(contentsOf: legacy) == retained)
        if fault == "target" {
            #expect(history.filesRecoveryRequired && history.restoreError)
            #expect(try Data(contentsOf: mixed) == foreign)
        } else {
            #expect(!history.filesRecoveryRequired && !history.restoreError)
            #expect(try Data(contentsOf: mixed) == original)
            #expect(HistoryStore(root: root).restoredSessions.count == 10)
        }
    }

    @Test func preserveOtherLocalLibrariesAndRejectSharedOverlap() throws {
        defer { clean() }
        let voice = vocals
        let history = try seed()
        let row = try VocalReportTests().row()
        let data = try VocalFiles(.device, [VocalFileRow(row)]).bytes()
        let restore = try VocalFileReview(.restore(data), history: history, vocals: voice)
        _ = try restore.confirm(grant: restore.id)
        let saved = try VocalReportTests().row(control: true)
        #expect(history.saveVocal(saved, vocals: voice))
        let restored = folder.appending(path: VocalArchive.filename)
        let prior = try Data(contentsOf: restored)
        let exchange = folder.appending(path: DirectionExchange.filename)
        let shared = try DirectionExchange.encode([practice("Q.alpha")])
        try shared.write(to: exchange)
        let owner = HistoryStore(root: root)
        #expect(throws: ClearIssue.protected) {
            try owner.reviewClear(.web(.direction, .practice), vocals: voice)
        }
        try owner.reviewClear(.web(.sessions, .practice), vocals: voice).confirm(history: owner, vocals: voice)
        #expect(try Data(contentsOf: exchange) == shared)
        #expect(try Data(contentsOf: restored) == prior)
        #expect(try owner.restoredVocalRows(vocals: voice).map(\.id) == [row.id])
        #expect(voice.summaries == [saved])
        #expect(throws: ClearIssue.protected) { try owner.reviewClear(.web(.direction, .control), vocals: voice) }
    }
}
#endif
