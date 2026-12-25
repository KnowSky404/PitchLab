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

    private func preview(_ rows: [String], _ history: HistoryStore) throws -> WebRestoreReview {
        try WebRestoreReview(source: WebRestoreSource(bytes: backup(rows)), history: history,
                             token: #require(history.webRestoreToken))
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
        let review = try WebRestoreReview(source: source, history: history, token: #require(history.webRestoreToken))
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
        for data in [
            backup([]), backup([first, first]), backup([first, alias]), backup([second, #"{"schemaVersion":2}"#]),
            backup([second, first.replacingOccurrences(of: "completed", with: "incomplete")]),
            backup([first], version: 3), Data(export.utf8), Data(repeating: 32, count: 950_001)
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
        let (round, signal) = try PracticePlaybackTests.completed()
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
