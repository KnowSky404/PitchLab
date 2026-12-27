import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct FilesBackupTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let suite = UUID().uuidString
    private let settings = FilesBackup.Settings(theme: .dark, volume: 44, difficulty: 1200, solfege: false, target: 80)
    private var archive: URL { root.appending(path: "manual").appending(path: FilesLibrary.filename) }
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var values: WebPreferenceReview.Values { .init(defaults) }
    private var vocals: VocalHistory { VocalHistory(folder: root.appending(path: "voice")) }
    private var store: WebPreferenceReview.Store {
        .init(defaults: defaults) { edits in
            for (key, value) in edits { defaults.set(value, forKey: key) }
        }
    }

    private func cleanup() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: root)
    }

    private func row(_ id: UUID = UUID(), _ correct: Int = 7) throws -> FilesLibrary.Row {
        let score = try #require(HistoryEntry(id: id, completedAt: Date(timeIntervalSince1970: 1_800_000_000.123),
                                             mode: .practice, level: 1200, correct: correct))
        return .init(score: score, answers: nil)
    }

    private func importing(_ rows: [FilesLibrary.Row], _ history: HistoryStore) throws -> FilesReview {
        try FilesReview(history: history, vocals: vocals, store: store,
                        restoring: FilesBackup.apple(settings, FilesLibrary(rows: rows)).bytes())
    }

    @Test func defaultIsScoresOnlyAndPerRequestGrantsAreNotTransferable() throws {
        defer { cleanup() }
        let original = HistoryStore(root: root.appending(path: "original"))
        for mode in DirectionMode.allCases {
            let (round, signal) = try PracticePlaybackTests.completed(mode: mode, scope: original.answerScope)
            #expect(original.record(round, id: signal.id, playback: signal))
        }
        func export(_ detailed: Bool = false) throws -> FilesReview {
            try FilesReview(history: original, vocals: vocals, store: store, details: detailed)
        }
        let summary = try export()
        #expect(summary.file.count == 2 && summary.file.detailed == 0)
        let summaryBytes = try #require(try summary.confirm())
        #expect(!String(decoding: summaryBytes, as: UTF8.self).contains("answers"))
        let stale = try export(true)
        stale.cancel()
        #expect(throws: ManualError.conflict) { try stale.confirm(allowingDetails: stale.id) }
        let fresh = try export(true)
        #expect(throws: FilesIssue.self) { try fresh.confirm(allowingDetails: stale.id) }
        let authorized = try export(true)
        #expect(authorized.file.detailed == 2)
        let data = try #require(try authorized.confirm(allowingDetails: authorized.id))
        #expect(throws: ManualError.conflict) { try authorized.confirm(allowingDetails: authorized.id) }
        let history = HistoryStore(root: root)
        func review() throws -> FilesReview {
            try FilesReview(history: history, vocals: vocals, store: store, restoring: data)
        }
        #expect(throws: FilesIssue.self) { try review().confirm() }
        #expect(throws: FilesIssue.self) { try review().confirm(allowingDetails: authorized.id) }
        #expect(history.importedFileRows.isEmpty)
        let restore = try review()
        _ = try restore.confirm(allowingDetails: restore.id)
        #expect(history.importedFileRows.count == 2)
        #expect(try review().additions == 0)
        let restarted = HistoryStore(root: root)
        #expect(try restarted.transferRows(.apple).isEmpty)
        #expect(restarted.entries.isEmpty && restarted.restoredSessions.isEmpty)
        for item in restarted.importedFileRows {
            #expect(restarted.checkedFileRow(item.id)?.answers?.trials.count == item.score.total)
        }
        let reexport = try FilesReview(history: restarted, vocals: vocals, store: store, details: true)
        #expect(try reexport.confirm(allowingDetails: reexport.id) == data)
        let redacted = try FilesReview(history: restarted, vocals: vocals, store: store)
        #expect(try redacted.confirm() == summaryBytes)
        guard case .apple(_, let library) = restore.file else { Issue.record("Wrong profile"); return }
        let detached = FilesLibrary.Row(score: library.rows[0].score, answers: library.rows[1].answers)
        #expect(throws: ManualError.invalid) { try FilesLibrary(rows: [detached]).bytes() }
    }

    @Test func previewUsesFrozenSettingsAndActualAdditions() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let score = try row()
        defaults.set(89, forKey: DirectionPracticeGoal.preferenceKey)
        let plan = try importing([score], history)
        #expect(plan.restoreEffect == .appleRounds)
        #expect(plan.previousSettings == .init(theme: .system, volume: 35, difficulty: 1200,
                                               solfege: true, target: 89))
        #expect(plan.changedSettings == 4)
        defaults.set(0.55, forKey: "volume")
        #expect(plan.previousSettings?.volume == 35)
        #expect(throws: ManualError.conflict) { try plan.confirm() }
        #expect(history.importedFileRows.isEmpty && values.volume == 0.55)
        let retry = try importing([score], history)
        #expect(retry.previousSettings?.volume == 55)
        _ = try retry.confirm()
        let duplicate = try importing([score], history)
        #expect(duplicate.restoreEffect == .unchanged)
        #expect(duplicate.changedSettings == 0)
        defaults.set(25, forKey: DirectionSetup.preferenceKey)
        let settingsOnly = try importing([score], history)
        #expect(settingsOnly.restoreEffect == .settingsOnly)
        #expect(settingsOnly.changedSettings == 1)
        #expect(settingsOnly.previousSettings?.difficulty == 25)
        settingsOnly.cancel()
        #expect(throws: ManualError.conflict) { try settingsOnly.confirm() }
        #expect(values.difficulty == 25 && history.importedFileRows == [score])
    }

    @Test func mergeOrRejectWithoutRewritingExistingScores() throws {
        defer { cleanup() }
        let device = HistoryFolder(url: root.appending(path: "device"))
        let old = try row(), one = try row(), two = try row()
        try device.save(old.score)
        let history = HistoryStore(root: root)
        let plan = try importing([old, one], history)
        #expect(plan.additions == 1)
        let before = values
        plan.cancel()
        #expect(throws: ManualError.conflict) { try plan.confirm() }
        #expect(history.importedFileRows.isEmpty && values == before)
        _ = try importing([old, one], history).confirm()
        #expect(try FilesBackup.Settings(current: values) == settings)
        let bytes = try Data(contentsOf: archive)
        for id in [one.id, old.id] {
            #expect(throws: ManualError.conflict) { try importing([two, row(id, 8)], history) }
        }
        #expect(throws: ManualError.conflict) { try importing([one, one], history) }
        #expect(try Data(contentsOf: archive) == bytes)
        #expect(try device.load(old.id) == old.score)
        let stale = try importing([two], history)
        _ = try importing([row()], history).confirm()
        #expect(throws: ManualError.conflict) { try stale.confirm() }
        #expect(history.importedFileRows.allSatisfy { $0.id != two.id })
        let late = try importing([two], history)
        history.suspend()
        #expect(throws: ManualError.conflict) { try late.confirm() }
    }

    @Test func unsupportedOrAmbiguousInputFailsClosed() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let valid = try importing([row()], history).file.bytes()
        let json = String(decoding: valid, as: UTF8.self)
        for (key, replacement) in [(#""version":2"#, #""version":3"#), (#""target":80"#, #""target":80,"target":80"#),
                                   (#""solfege":false"#, #""solfege":0"#), (#""correct":7"#, #""correct":11"#),
                                   (#""target":80"#, #""target":80,"trace":[]"#)] {
            let changed = json.replacingOccurrences(of: key, with: replacement)
            #expect(changed != json)
            #expect(throws: (any Error).self) { try FilesBackup.read(Data(changed.utf8)) }
        }
        #expect(throws: ManualError.tooLarge) { try FilesBackup.read(Data(count: ManualBackup.limit + 1)) }
        let late = try importing([row()], history)
        defaults.set(0.21, forKey: "volume")
        #expect(throws: ManualError.conflict) { try late.confirm() }
        defaults.set("unsupported", forKey: "appearance")
        #expect(throws: FilesIssue.self) { try importing([row()], history) }
        #expect(history.importedFileRows.isEmpty)
    }

    @Test func forcedOrInterruptedSettingsRestoreRollsBackBothScopes() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let one = try row(), two = try row()
        _ = try importing([one], history).confirm()
        defaults.set("light", forKey: "appearance")
        let initial = values
        let bytes = try Data(contentsOf: archive)
        let input = try importing([two], history).file.bytes()
        let denied = WebPreferenceReview.Store(defaults: defaults, isForced: { $0 == "appearance" }) { _ in
            Issue.record("Managed settings must not be written")
        }
        let attempt = try FilesReview(history: history, vocals: vocals, store: denied, restoring: input)
        #expect(throws: ManualError.conflict) { try attempt.confirm() }
        let interrupted = WebPreferenceReview.Store(defaults: defaults) { edits in
            store.publish(edits)
            history.suspend()
        }
        let late = try FilesReview(history: history, vocals: vocals, store: interrupted, restoring: input)
        #expect(throws: ManualError.conflict) { try late.confirm() }
        #expect(values == initial)
        #expect(try Data(contentsOf: archive) == bytes)
        #expect(HistoryStore(root: root).importedFileRows == [one])
    }

    @Test(arguments: ["invalid", "missing", "undo"])
    func invalidReadbackNeverBecomesAValidDefault(_ fault: String) throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        defaults.set(fault == "undo" ? "system" : "dark", forKey: "appearance")
        let proposed = FilesBackup.Settings(theme: fault == "undo" ? .dark : .system, volume: 44,
                                            difficulty: 1200, solfege: false, target: 80)
        let data = try FilesBackup.apple(proposed, FilesLibrary(rows: [row()])).bytes()
        var writes = 0
        let injected = WebPreferenceReview.Store(defaults: defaults) { edits in
            writes += 1
            store.publish(edits)
            if fault == "undo" && writes == 1 { history.suspend(); return }
            if writes == 1 || fault == "undo" {
                if fault == "missing" { defaults.removeObject(forKey: "appearance") }
                else { defaults.set("unsupported", forKey: "appearance") }
            } else {
                #expect(edits["appearance"] == nil)
            }
        }
        let plan = try FilesReview(history: history, vocals: vocals, store: injected, restoring: data)
        #expect(throws: ManualError.uncertain) { try plan.confirm() }
        #expect(history.filesRecoveryRequired)
        #expect(defaults.string(forKey: "appearance") == (fault == "missing" ? nil : "unsupported"))
        #expect(values.volume == 0.35 && values.solfege)
        #expect(!FileManager.default.fileExists(atPath: archive.path))
    }

    #if DEBUG && targetEnvironment(simulator)
    @Test(arguments: ["combined", "web", "exchange"])
    func accountForAnAppleReplacementDuringPublication(_ path: String) throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        _ = try importing([row()], history).confirm()
        defaults.set("light", forKey: "appearance")
        let original = values
        let data = try web([webRows()[0]])
        let key = try WebFileInspection.sessions(data).rows[0].id
        let id = try #require(UUID(uuidString: key))
        let other = try FilesLibrary(rows: [row(id)]).bytes()
        let review = try FilesReview(history: history, vocals: vocals, store: store, restoring: data)
        history.afterFilePublication = { try other.write(to: archive, options: .atomic) }
        if path == "combined" {
            #expect(throws: ManualError.conflict) { try review.confirm(allowingDetails: review.id) }
        } else if path == "web" {
            let token = try #require(history.webRestoreToken)
            let legacy = try WebRestoreReview(source: WebRestoreSource(bytes: data), history: history,
                                              token: token, vocals: vocals)
            #expect(throws: ManualError.conflict) { try legacy.confirm(in: history) }
        } else {
            let source = try ExchangeRow(webSource: webRows()[0])
            #expect(throws: ManualError.conflict) {
                try history.importExchange([source], expected: [], fromFile: true)
            }
        }
        #expect(history.filesError && history.importedFileRows.isEmpty)
        #expect(values == original && history.restoredSessions.isEmpty)
        #expect(try Data(contentsOf: archive) == other)
        let reopened = HistoryStore(root: root)
        #expect(reopened.sharedHistory.isEmpty)
        #expect(reopened.restoredSessions.isEmpty && reopened.importedFileRows.map(\.id) == [id])
    }

    @Test func uncertainPublicationKeepsANonsensitiveRecoveryWarningBeyondRevocation() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let plan = try importing([row()], history)
        let bytes = Data("unverified".utf8)
        let prior = values
        history.afterFilePublication = { try bytes.write(to: archive) }
        #expect(throws: ManualError.uncertain) { try plan.confirm() }
        history.suspend()
        #expect(history.filesRecoveryRequired && history.fileScope == nil)
        #expect(history.importedFileRows.isEmpty && values == prior)
        #expect(try Data(contentsOf: archive) == bytes)
    }
    #endif

    @Test func outsideMutationAndLinksNeverRedirectRestore() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        _ = try importing([row()], history).confirm()
        let late = try importing([row()], history)
        let outside = root.appending(path: "preserved")
        try FileManager.default.moveItem(at: archive, to: outside)
        let backup = try Data(contentsOf: outside)
        try FileManager.default.createSymbolicLink(at: archive, withDestinationURL: outside)
        #expect(throws: (any Error).self) { try late.confirm() }
        #expect(history.filesError && history.importedFileRows.isEmpty)
        #expect(HistoryStore(root: root).fileScope == nil)
        #expect(try Data(contentsOf: outside) == backup)
    }

    private func webRows() throws -> [String] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let direction = folder.appending(path: "../../../shared/test-vectors/direction-exchange-v1.txt")
        let row = try DirectionExchange.decode(Data(contentsOf: direction)).first { $0.isWeb }
        let text = try String(contentsOf: folder.appending(path: "Fixtures/web-vocal-v2.txt"), encoding: .utf8)
        return try [#require(row).source] + text.split(separator: "\n").map(String.init)
    }

    private func web(_ rows: [String]) -> Data {
        let v = rows.count == 1 && rows.first?.contains(#""schemaVersion":1"#) == true || rows.isEmpty ? 1 : 2
        return Data(#"{"schemaVersion":\#(v),"syncVersion":\#(v),"sessions":[\#(rows.joined(separator: ","))],"settings":{"theme":"dark","volume":44,"difficulty":1200,"solfege":false,"target":80}}"#.utf8)
    }

    @Test(arguments: ["settings", "direction", "mixed"])
    func webRoundTripUsesOnlyVerifiedOriginalSessions(_ name: String) throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let all = try webRows()
        let rows = name == "settings" ? [] : name == "direction" ? [all[0]] : all
        let restore = try FilesReview(history: history, vocals: vocals, store: store, restoring: web(rows))
        #expect(restore.restoreEffect == (rows.isEmpty ? .settingsOnly : .webRounds))
        #expect(restore.additions == rows.count)
        #expect(restore.file.detailed == rows.count)
        _ = try restore.confirm(allowingDetails: rows.isEmpty ? nil : restore.id)
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries.isEmpty && reopened.importedFileRows.isEmpty)
        let quiet = try FilesReview(history: reopened, vocals: vocals, store: store, exporting: .web)
        #expect(quiet.restoreEffect == nil && quiet.previousSettings == nil)
        #expect(try quiet.confirm() == web([]))
        let full = try FilesReview(history: reopened, vocals: vocals, store: store, exporting: .web, details: !rows.isEmpty)
        let data = try #require(try full.confirm(allowingDetails: full.id))
        let result = rows.isEmpty ? [] : try WebFileInspection.sessions(data).rows.map(\.source)
        #expect(result.sorted() == rows.sorted())
        #expect(try FilesBackup.read(data).settings == settings)
        let again = try FilesReview(history: reopened, vocals: vocals, store: store, restoring: data)
        #expect(again.additions == 0)
        #expect(again.restoreEffect == .unchanged)
        Attachment.record(data, named: "SwiftFiles-" + name + ".json")
    }

    @Test func duplicateTrialsStillNeedPermissionForSettingsOnly() throws {
        defer { cleanup() }
        let history = HistoryStore(root: root)
        let data = web(try webRows())
        func preview() throws -> FilesReview {
            try FilesReview(history: history, vocals: vocals, store: store, restoring: data)
        }
        let initial = try preview()
        _ = try initial.confirm(allowingDetails: initial.id)
        let revision = history.restoreRevision
        defaults.set(89, forKey: DirectionPracticeGoal.preferenceKey)
        let denied = try preview()
        #expect(denied.restoreEffect == .settingsOnly && denied.file.detailed > 0)
        #expect(throws: FilesIssue.permission) { try denied.confirm(allowingDetails: initial.id) }
        #expect(values.goal == 89)
        let accepted = try preview()
        _ = try accepted.confirm(allowingDetails: accepted.id)
        #expect(values.goal == 80 && history.restoreRevision == revision)
        #expect(try preview().restoreEffect == .unchanged)
    }

    @Test func tracesAndDuplicateSessionsAreRejectedEntirely() throws {
        defer { cleanup() }
        let rows = try webRows()
        let points = (0..<125).map { "[\($0 * 40),440]" }.joined(separator: ",")
        let traced = rows[1].replacingOccurrences(of: #""trace":null"#, with: #""trace":[\#(points)]"#)
        #expect(throws: FilesIssue.self) { try FilesBackup.read(web([rows[0], traced])) }
        #expect(throws: ManualError.conflict) { try FilesBackup.read(web([rows[0], rows[0]])) }
    }
}
