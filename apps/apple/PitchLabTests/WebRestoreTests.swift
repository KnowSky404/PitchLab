import Foundation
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
            try FileManager.default.removeItem(at: folder)
        }
        try DirectionImportReview(rows: [web], history: store).confirm(history: store)
        #expect(throws: ManualError.conflict) { try ready.confirm(in: store) }
        #expect(try preview([row], store).duplicates == 1)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(store.sharedHistory == [web])
    }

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
        history.afterFilePublication = nil
        #endif
        let malformed = Data("damaged".utf8)
        try malformed.write(to: file, options: .atomic)
        #expect(throws: ManualError.self) { try addition.confirm(in: history) }
        let restarted = HistoryStore(root: root)
        #expect(restarted.restoreError && restarted.webRestoreToken == nil)
        #expect(try Data(contentsOf: file) == malformed)
    }
}
