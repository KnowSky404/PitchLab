import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct RecentActivityTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    private func direction(_ time: Int, _ mode: DirectionMode = .practice, id: UUID = UUID()) throws -> HistoryEntry {
        try #require(HistoryEntry(
            id: id, completedAt: base.addingTimeInterval(Double(time)), mode: mode, level: 700, correct: 8
        ))
    }

    private func vocal(
        _ time: Int, _ mode: VocalSummary.Mode, quiet: Bool = false, id: UUID = UUID()
    ) throws -> VocalSummary {
        let silence: [String: Any] = [
            "outcome": "unmeasurable", "coverage": 0, "targetHz": 440, "longestMs": 0, "replayed": false
        ]
        let miss: [String: Any] = [
            "outcome": "failure", "coverage": 0.8, "targetHz": 440, "longestMs": 0, "replayed": false,
            "meanAbsoluteCents": 80, "sdCents": 4
        ]
        let hit: [String: Any] = [
            "outcome": "success", "coverage": 0.8, "targetHz": 440, "longestMs": 1500, "replayed": false,
            "meanAbsoluteCents": 10, "sdCents": 4, "finalCents": 5
        ]
        var input: [String: Any] = [
            "id": id.uuidString, "date": base.timeIntervalSinceReferenceDate + Double(time), "mode": mode.rawValue
        ]
        if mode == .control {
            input["motion"] = "steady"
            input["trials"] = [[
                "outcome": "success", "coverage": 0.8, "changeCents": 0, "sdCents": 4,
                "consistency": 1, "replayed": false
            ] as [String: Any]]
        } else {
            input["holdMs"] = 1000
            input["tolerance"] = 25
            input["trials"] = quiet ? Array(repeating: silence, count: mode == .unassisted ? 3 : 1)
                : (mode == .unassisted ? [hit, miss, silence] : [miss])
        }
        let value = try JSONDecoder().decode(VocalSummary.self, from: JSONSerialization.data(withJSONObject: input))
        try #require(value.valid)
        return value
    }

    @Test func completionOrderAcrossSourcesAndOlderAssessment() throws {
        let oldest = try direction(1, .assessment)
        let practice = try direction(3)
        let assessment = try vocal(2, .unassisted)
        let delayed = try vocal(4, .delayed)
        let control = try vocal(5, .control)
        let result = RecentActivity(direction: [practice, oldest], vocals: [delayed, assessment, control])
        #expect(result.savedCount == 5)
        try #require(result.recent.count == 3)
        #expect(result.recent.map(\.id) == [.vocal(control.id), .vocal(delayed.id), .direction(practice.id)])
        #expect(result.recent[2].score == RecentActivity.Score(successes: 8, measurable: 10))
        #expect(result.recent[1].score == RecentActivity.Score(successes: 0, measurable: 1))
        #expect(result.latestAssessment?.id == .vocal(assessment.id))
        #expect(result.latestAssessment?.score == RecentActivity.Score(successes: 1, measurable: 2))
        #expect(result.latestAssessment?.total == 3)
    }

    @Test func tiesDoNotInventOrderOrCollideAcrossSources() throws {
        let row = try direction(5, .assessment)
        let quiet = try vocal(5, .unassisted, quiet: true, id: row.id)
        let combined = RecentActivity(direction: [row], vocals: [quiet])
        #expect(combined.recent.map(\.id) == [.direction(row.id), .vocal(row.id)])
        #expect(combined.savedCount == 2)
        #expect(combined.latestAssessment == nil)
        let later = try vocal(6, .unassisted)
        let resolved = RecentActivity(direction: [row], vocals: [quiet, later])
        #expect(resolved.latestAssessment?.id == .vocal(later.id))
        let reversed = RecentActivity(direction: [row], vocals: [later, quiet])
        #expect(reversed.latestAssessment?.id == resolved.latestAssessment?.id)
        let newest = RecentActivity(direction: [try direction(4, .assessment)], vocals: [quiet])
        let last = try #require(newest.latestAssessment)
        #expect(last.kind == .vocal(.unassisted))
        #expect(last.score == nil)
        let directionOnly = RecentActivity(direction: [row], vocals: [try vocal(6, .guided)])
        #expect(directionOnly.latestAssessment?.score == RecentActivity.Score(successes: 8, measurable: 20))
    }

    @Test func visibleImportsButNoExchangeOrStaleVocalResults() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let history = HistoryStore(root: root)
        let folder = root.appending(path: "voice")
        let vocals = VocalHistory(folder: folder)
        @MainActor func activity() -> RecentActivity? { history.recentActivity(vocals: vocals, sceneActive: true) }
        #expect(activity()?.savedCount == 0)
        #expect(activity()?.recent.isEmpty == true)
        let imported = try direction(2)
        try history.importManual([imported], expected: [])
        let shared = try ExchangeRow(apple: direction(4, .assessment))
        try history.importExchange([shared], expected: history.transferRows(.exchange))
        #expect(history.sharedHistory == [shared])
        let saved = try vocal(3, .control)
        #expect(vocals.save(saved))
        #expect(activity()?.recent.map(\.id) == [.vocal(saved.id), .direction(imported.id)])
        #expect(activity()?.savedCount == 2)
        #expect(activity()?.latestAssessment == nil)
        #expect(history.recentActivity(vocals: vocals, sceneActive: false) == nil)
        #expect(vocals.delete(saved, reviewedAt: vocals.revision))
        #expect(activity()?.savedCount == 1)
        #expect(activity()?.recent.map(\.id) == [.direction(imported.id)])
        try Data().write(to: folder.appending(path: "vocal-summaries-v1.json"))
        let unreadable = VocalHistory(folder: folder)
        #expect(unreadable.failed)
        #expect(history.recentActivity(vocals: unreadable, sceneActive: true) == nil)
        let device = root.appending(path: "device")
        try FileManager.default.createDirectory(at: device, withIntermediateDirectories: true)
        try Data().write(to: device.appending(path: "broken.json"))
        let damaged = HistoryStore(root: root)
        #expect(damaged.storageError)
        #expect(damaged.recentActivity(vocals: vocals, sceneActive: true) == nil)
    }

    @Test func privateRowsAndUnresolvedCompletionsStayHidden() async throws {
        let name = root.lastPathComponent
        let defaults = try #require(UserDefaults(suiteName: name))
        defer {
            try? FileManager.default.removeItem(at: root)
            defaults.removePersistentDomain(forName: name)
        }
        let cloud = ActivityCloud()
        cloud.rows = [try direction(2, .assessment)]
        let history = HistoryStore(root: root, cloud: cloud, defaults: defaults)
        let vocals = VocalHistory(folder: root.appending(path: "voice"))
        @MainActor func activity() -> RecentActivity? { history.recentActivity(vocals: vocals, sceneActive: true) }
        let (round, signal) = try PracticePlaybackTests.completed()
        #expect(history.record(round, id: signal.id, at: base))
        history.enable()
        #expect(activity() == nil)
        await history.waitForIdle()
        #expect(history.entries.count == 2)
        #expect(activity()?.savedCount == 1)
        #expect(activity()?.latestAssessment == nil)
        #expect(activity()?.recent.map(\.id) == [.direction(signal.id)])
        let reopened = HistoryStore(root: root, cloud: cloud, defaults: defaults)
        #expect(reopened.recentActivity(vocals: vocals, sceneActive: true) == nil)
        #expect(history.record(round, id: UUID(), at: base.addingTimeInterval(3)))
        #expect(activity() == nil)
        await history.waitForIdle()
        #expect(history.status == .pending)
        #expect(activity() == nil)
        history.accountChanged()
        #expect(activity() == nil)
        history.disable()
        #expect(activity()?.recent.map(\.id) == [.direction(signal.id)])
    }
}

@MainActor
private final class ActivityCloud: HistoryCloud {
    var rows: [HistoryEntry] = []
    func account() async throws -> String { "synthetic" }
    func fetch(for account: String) async throws -> [HistoryEntry] { rows }
    func upload(_ entries: [HistoryEntry], for account: String) async throws { throw HistoryCloudError.temporary }
}
