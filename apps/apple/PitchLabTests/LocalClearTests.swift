import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct LocalClearTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var voice: URL { root.appending(path: "voice") }
    private var details: URL { root.appending(path: "device-practice-details-v1") }
    private var device: HistoryFolder { HistoryFolder(url: root.appending(path: "device")) }
    private var manual: ManualArchive { ManualArchive(root: root) }
    private let practice = ClearCategory.direction(.device, .practice, detailsOnly: false)
    private func cleanup() { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    private func add(_ history: HistoryStore, _ mode: DirectionMode = .practice) throws -> HistoryEntry {
        let (round, playback) = try PracticePlaybackTests.completed(mode: mode, scope: history.answerScope)
        #expect(history.record(round, id: playback.id, playback: playback))
        let entry = try #require(history.entries.first { $0.id == playback.id })
        #expect(history.deviceAnswers(entry)?.count == entry.total)
        return entry
    }

    @Test(arguments: DirectionMode.allCases)
    func cancelExpireAndRemoveOnlyReviewedMode(_ mode: DirectionMode) throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let edited = try add(history, mode)
        let other = try add(history, mode == .practice ? .assessment : .practice)
        let request = ClearCategory.direction(.device, mode, detailsOnly: true)
        let cancelled = try history.reviewClear(request, vocals: vocals)
        cancelled.cancel()
        #expect(throws: ClearIssue.changed) { try cancelled.confirm(history: history, vocals: vocals) }
        let stale = try history.reviewClear(request, vocals: vocals)
        history.suspend()
        #expect(throws: ClearIssue.changed) { try stale.confirm(history: history, vocals: vocals) }
        let changed = try history.reviewClear(request, vocals: vocals)
        let extra = try add(history, mode)
        #expect(throws: ClearIssue.changed) { try changed.confirm(history: history, vocals: vocals) }
        #expect(history.deviceAnswers(edited) != nil)
        let current = try history.reviewClear(request, vocals: vocals)
        #expect(current.scope.answerSets == 2 && current.scope.trials == edited.total * 2)
        #expect(current.scope.conditions == 2 && current.scope.removedScores == 0)
        try current.confirm(history: history, vocals: vocals)
        #expect(throws: ClearIssue.changed) { try current.confirm(history: history, vocals: vocals) }
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries.count == 3)
        #expect(reopened.deviceAnswers(edited) == nil && reopened.deviceAnswers(extra) == nil)
        #expect(reopened.deviceAnswers(other) != nil)
        let delete = try reopened.reviewClear(.direction(.device, mode, detailsOnly: false), vocals: vocals)
        #expect(delete.scope.removedScores == 2 && delete.scope.answerSets == 0)
        try delete.confirm(history: reopened, vocals: vocals)
        #expect(HistoryStore(root: root).entries == [other])
    }

    @Test func rejectReplacedFilesLinksAndPendingRows() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try add(history)
        let old = try history.reviewClear(practice, vocals: vocals)
        let path = device.file(row.id)
        let bytes = try Data(contentsOf: path)
        try bytes.write(to: path, options: [.atomic, .completeFileProtection])
        #expect(throws: ClearIssue.changed) { try old.confirm(history: history, vocals: vocals) }
        let queue = root.appending(path: "pending-synthetic")
        try FileManager.default.createDirectory(at: queue, withIntermediateDirectories: true)
        let pending = queue.appending(path: path.lastPathComponent)
        try bytes.write(to: pending)
        #expect(throws: ClearIssue.protected) { try history.reviewClear(practice, vocals: vocals) }
        #expect(try Data(contentsOf: pending) == bytes)
        try FileManager.default.removeItem(at: pending)
        let alternate = root.appending(path: "original")
        try FileManager.default.moveItem(at: details, to: alternate)
        try FileManager.default.createSymbolicLink(at: details, withDestinationURL: alternate)
        #expect(throws: (any Error).self) { try history.reviewClear(practice, vocals: vocals) }
        #expect(try Data(contentsOf: path) == bytes)
        #expect(try FileManager.default.contentsOfDirectory(atPath: alternate.path).count == 1)
    }

    @Test func caughtPartialRemovalRestoresScoresAndDetailsAndRefusesOverwrite() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let first = try add(history), second = try add(history)
        var steps = 0
        history.afterFilePublication = {
            steps += 1
            if steps == 3 { throw ManualError.conflict }
        }
        let plan = try history.reviewClear(practice, vocals: vocals)
        #expect(throws: ManualError.conflict) { try plan.confirm(history: history, vocals: vocals) }
        #expect(steps == 3)
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries.count == 2)
        #expect(reopened.deviceAnswers(first) != nil && reopened.deviceAnswers(second) != nil)
        let retry = try history.reviewClear(practice, vocals: vocals)
        let changed = try #require(retry.scope.files.first).url
        history.afterFilePublication = {
            try Data("external".utf8).write(to: changed, options: .withoutOverwriting)
            throw ManualError.invalid
        }
        #expect(throws: ClearIssue.recovery) { try retry.confirm(history: history, vocals: vocals) }
        #expect(history.fileScope == nil && history.filesRecoveryRequired)
        #expect(try Data(contentsOf: changed) == Data("external".utf8))
    }

    @Test func separateLegacyAndPortableImportsPreserveNativeAndOtherMode() throws {
        defer { cleanup() }
        let original = HistoryStore(root: root.appending(path: "fixture")), vocals = VocalHistory(folder: voice)
        try add(original)
        try add(original, .assessment)
        let library = try original.fileSnapshot(includingAnswers: true, vocals: vocals)
        let a = try #require(HistoryEntry(id: UUID(), completedAt: .now, mode: .practice, level: 1200, correct: 9))
        let b = try #require(HistoryEntry(id: UUID(), completedAt: .now, mode: .assessment, level: 1200, correct: 18))
        try manual.replace([a, b])
        let folder = root.appending(path: "manual")
        let path = folder.appending(path: FilesLibrary.filename)
        let before = try library.bytes()
        try before.write(to: path)
        let history = HistoryStore(root: root)
        let native = try add(history)
        func clear(_ source: ClearCategory.Source, _ detail: Bool) throws {
            let plan = try history.reviewClear(.direction(source, .practice, detailsOnly: detail), vocals: vocals)
            try plan.confirm(history: history, vocals: vocals)
        }
        history.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try clear(.files, true) }
        #expect(try Data(contentsOf: path) == before)
        #expect(try manual.load().count == 2)
        history.afterFilePublication = nil
        try clear(.files, true)
        let restored = try manual.portableLibrary().rows
        #expect(restored.count == 2)
        #expect(restored.first { $0.score.mode == .practice }?.answers == nil)
        #expect(restored.first { $0.score.mode == .assessment }?.answers != nil)
        try clear(.scores, false)
        try clear(.files, false)
        #expect(try manual.load() == [b])
        let reopened = HistoryStore(root: root)
        #expect(reopened.importedFileRows == library.rows.filter { $0.score.mode == .assessment })
        #expect(reopened.entries.contains(native) && reopened.entries.count == 2)
        #expect(reopened.deviceAnswers(native) != nil)
        #expect(try ClearFile.names(in: folder).count == 2)
    }

    @Test func protectedArchiveBlocksOverlapAndRevokesDuringPublication() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try add(history)
        let shared = try ExchangeRow(apple: row)
        let plan = try history.reviewClear(practice, vocals: vocals)
        history.afterFilePublication = { try manual.replaceExchange([shared]) }
        #expect(throws: ClearIssue.protected) { try plan.confirm(history: history, vocals: vocals) }
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries == [row] && reopened.deviceAnswers(row) != nil)
        #expect(throws: ClearIssue.protected) { try reopened.reviewClear(practice, vocals: vocals) }
        #expect(try manual.loadExchange() == [shared])
    }

    @Test func exclusiveVocalExportAndReversiblePublication() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let control = try VocalReportTests().row(control: true)
        let other = try VocalReportTests().row()
        #expect(vocals.save(control) && vocals.save(other))
        let plan = try history.reviewClear(.vocal(.control), vocals: vocals)
        let lease = try vocals.beginExport(reviewedAt: vocals.revision, rows: [control])
        _ = withExtendedLifetime(lease) {
            #expect(throws: ClearIssue.busy) { try plan.confirm(history: history, vocals: vocals) }
        }
        #expect(vocals.summaries == [other, control])
    }

    @Test func answerOnlyRefusesAnIndependentScoreReplacementDuringPublication() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let first = try add(history)
        let revised = try #require(HistoryEntry(id: first.id, completedAt: first.completedAt,
                                                mode: .practice, level: first.level, correct: (first.correct + 1) % 10))
        let path = PracticeDetailFolder(url: details).file(first.id)
        let original = try Data(contentsOf: path)
        let plan = try history.reviewClear(.direction(.device, .practice, detailsOnly: true), vocals: vocals)
        history.afterFilePublication = {
            try JSONEncoder().encode(revised).write(to: device.file(first.id), options: [.atomic, .completeFileProtection])
        }
        #expect(throws: ClearIssue.changed) { try plan.confirm(history: history, vocals: vocals) }
        #expect(history.storageError && history.entries.isEmpty)
        #expect(try Data(contentsOf: path) == original)
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries == [revised] && reopened.deviceAnswers(revised) == nil)
    }

    @Test func compensationCannotRecreatePrivateAnswersInAReplacementDirectory() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try add(history)
        let plan = try history.reviewClear(practice, vocals: vocals)
        history.afterFilePublication = {
            try FileManager.default.moveItem(at: details, to: root.appending(path: "detached"))
            try FileManager.default.createDirectory(at: details, withIntermediateDirectories: false)
            throw ManualError.conflict
        }
        #expect(throws: ClearIssue.recovery) { try plan.confirm(history: history, vocals: vocals) }
        #expect(history.filesRecoveryRequired && history.fileScope == nil)
        #expect(try ClearFile.names(in: details).isEmpty)
        #expect(HistoryStore(root: root).entries == [row])
    }

    @Test(arguments: ["missing", "linked", "replaced"])
    func changedVocalSourceImmediatelyHidesCachedRows(_ change: String) throws {
        defer { cleanup() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try VocalReportTests().row(control: true)
        #expect(vocals.save(row))
        let plan = try history.reviewClear(.vocal(.control), vocals: vocals)
        let file = voice.appending(path: "vocal-summaries-v1.json")
        let saved = root.appending(path: "saved")
        try FileManager.default.moveItem(at: file, to: saved)
        if change == "linked" { try FileManager.default.createSymbolicLink(at: file, withDestinationURL: saved) }
        if change == "replaced" { try JSONEncoder().encode([VocalSummary]()).write(to: file) }
        #expect(throws: (any Error).self) { try plan.confirm(history: history, vocals: vocals) }
        #expect(vocals.failed && vocals.visibleSummaries.isEmpty)
        #expect(try JSONDecoder().decode([VocalSummary].self, from: Data(contentsOf: saved)) == [row])
        #expect(VocalHistory(folder: voice).visibleSummaries.isEmpty)
    }
}
