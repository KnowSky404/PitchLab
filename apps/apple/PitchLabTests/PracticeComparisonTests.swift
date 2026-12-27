import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct PracticeComparisonTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let goal = DirectionPracticeGoal(90)

    private func date(_ second: Int) -> Date {
        Date(timeIntervalSince1970: Double(1_800_000_000 + second))
    }

    private func add(
        _ store: HistoryStore, at second: Int, correct: Int = 5, level: Int = 200,
        volume: Double = 0.25, legacy: Bool = false, mode: DirectionMode = .practice
    ) throws {
        var round = try DirectionRound(mode: mode, level: level) { 0.25 }
        var signal = store.answerScope.map { PracticePlayback(retaining: mode, in: $0) } ?? PracticePlayback()
        for index in 1...mode.trialCount {
            let request = round.play()
            let token = try #require(request)
            signal.observe(round, volume: volume)
            round.finish(token: token, success: true, now: 100)
            let right = round.current.direction
            let wrong: DirectionAnswer = right == .higher ? .lower : .higher
            round.answer(index <= correct ? right : wrong, now: 300)
            round.next()
        }
        let saved = store.record(round, id: signal.id, at: date(second), playback: legacy ? nil : signal)
        try #require(saved)
    }

    @Test func adviceUsesOnlyTheLastTwoVerifiedRoundsAtTheCurrentGoal() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let history = HistoryStore(root: root)
        try add(history, at: 1, correct: 1, volume: 0.35)
        try add(history, at: 2, correct: 10, volume: 0.35)
        try add(history, at: 3, correct: 1, volume: 0.40)
        try add(history, at: 4, correct: 9, volume: 0.35)
        try add(history, at: 5, correct: 20, volume: 0.35, mode: .assessment)
        let request = try #require(goal.home(in: history).comparison)
        let loaded = await request.series()
        let series = try #require(loaded)
        #expect(series.level == 200)
        #expect(series.volume == 0.35)
        #expect(series.chronological.map(\.correct) == [1, 10, 9])
        #expect(series.chronological.map(\.total) == [10, 10, 10])
        let snapshot = history.entries
        let chosen = try #require(DirectionPracticeGoal(89).advice(for: series))
        #expect(chosen == .init(previousMet: true, next: 100, bothMet: true))
        #expect(DirectionPracticeGoal(100).advice(for: series) == .init(previousMet: true, next: 200, bothMet: false))
        #expect(history.entries == snapshot)
        var setup = DirectionSetup(selection: chosen.next)
        #expect(setup.level(preference: 25) == 100)
        setup.mode = .assessment
        #expect(setup.level(preference: 25) == 1200)
        setup.mode = .practice
        #expect(setup.level(preference: 25) == 25)
        #expect(!request.mayPresent(in: history, sceneActive: false))
        try add(history, at: 6, correct: 10, volume: 0.35)
        #expect(!request.mayPresent(in: history, sceneActive: true))
        let updated = await goal.home(in: history).comparison?.series()
        let newer = try #require(updated)
        #expect(DirectionPracticeGoal(100).advice(for: newer) == .init(previousMet: false, next: 200, bothMet: false))
    }

    @Test func adviceNeverDescendsPastTheFloor() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let history = HistoryStore(root: root)
        try add(history, at: 1, correct: 6, level: 10)
        #expect(goal.home(in: history).comparison == nil)
        try add(history, at: 2, correct: 6, level: 10)
        let loaded = await goal.home(in: history).comparison?.series()
        let series = try #require(loaded)
        #expect(DirectionPracticeGoal(60).advice(for: series) == .init(previousMet: true, next: 10, bothMet: true))
        #expect(DirectionPracticeGoal(61).advice(for: series) == .init(previousMet: false, next: 10, bothMet: false))
    }

    @Test func fiveNewestMatchingScoresAreShownOldestFirst() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        for index in 1...6 { try add(store, at: index, correct: index) }
        try add(store, at: 7, correct: 1, volume: Double(0.25).nextUp)
        try add(store, at: 8, correct: 2, level: 100)
        try add(store, at: 9, correct: 3, mode: .assessment)
        try add(store, at: 10, correct: 10)
        let lookup = try #require(goal.home(in: store).comparison)
        let result = await lookup.series()
        let series = try #require(result)
        #expect(series.chronological.map(\.correct) == [3, 4, 5, 6, 10])
        #expect(series.chronological.map(\.completedAt) == [3, 4, 5, 6, 10].map(date))
        #expect(series.previousCorrect == 6)
    }

    @Test func retainNewerPairWithoutBridgingMissingConditions() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1, correct: 10)
        try add(store, at: 2, correct: 8, legacy: true)
        try add(store, at: 3, correct: 9)
        try add(store, at: 4, correct: 10)
        let lookup = try #require(goal.home(in: store).comparison)
        let result = await lookup.series()
        let series = try #require(result)
        #expect(series.chronological.map(\.correct) == [9, 10])
        #expect(series.previousCorrect == 9)
        #expect(store.clearDevicePracticeDetails() == .cleared)
        #expect(!lookup.mayPresent(in: store, sceneActive: true))
    }

    @Test func onlyTheLatestAndNearestVerifiedPracticeCanSuggestTheNextLevel() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1, correct: 10, level: 25)
        try add(store, at: 2, correct: 5, level: 25, volume: Double(0.25).nextUp)
        try add(store, at: 3, correct: 6, level: 200)
        try add(store, at: 4, correct: 9, level: 25)
        try add(store, at: 5, correct: 20, level: 25, mode: .assessment)
        let reopened = HistoryStore(root: root)

        @MainActor func suggestion(_ percent: Int) async -> DirectionPracticeGoal.Suggestion? {
            let goal = DirectionPracticeGoal(percent)
            let home = goal.home(in: reopened)
            guard case let .practice(_, level, _, met) = home.latest, let request = home.comparison,
                  let previous = await request.series()?.previousCorrect,
                  request.mayPresent(in: reopened, sceneActive: true) else { return nil }
            return goal.suggestion(level: level, latestMet: met, verifiedPrevious: previous)
        }

        // As on Web, use the current target. Do not silently round 89 or 95 to a preset.
        let initial = await suggestion(89)
        #expect(initial == .smaller(10))
        let stricter = await suggestion(95)
        #expect(stricter == nil)
        try add(reopened, at: 6, correct: 10, level: 25)
        let previousBelow = await suggestion(95)
        #expect(previousBelow == nil)
        let bothMet = await suggestion(90)
        #expect(bothMet == .smaller(10))
        #expect(reopened.clearDevicePracticeDetails() == .cleared)
        let afterClear = await suggestion(90)
        #expect(afterClear == nil)
        #expect(reopened.entries.count == 6)
    }

    @Test func findsTheClosestVerifiedMatchWithoutChangingTheVerdict() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1, correct: 9)
        try add(store, at: 2, correct: 7)
        try add(store, at: 3, correct: 6, volume: Double(0.25).nextUp)
        try add(store, at: 4, level: 100)
        try add(store, at: 5, correct: 10)
        try add(store, at: 6, mode: .assessment)
        let reopened = HistoryStore(root: root)
        let home = goal.home(in: reopened)
        #expect(home.latest == .practice(completed: date(5), level: 200, correct: 10, met: true))
        let lookup = try #require(home.comparison)
        let previous = await lookup.series()?.previousCorrect
        #expect(previous == 7)
        #expect(lookup.mayPresent(in: reopened, sceneActive: true))
        #expect(!lookup.mayPresent(in: reopened, sceneActive: false))
        #expect(reopened.clearDevicePracticeDetails() == .cleared)
        #expect(!lookup.mayPresent(in: reopened, sceneActive: true))
        let cleared = goal.home(in: reopened)
        #expect(cleared.latest == home.latest)
        #expect(cleared.comparison != lookup)
        let missing = await cleared.comparison?.series()?.previousCorrect
        #expect(missing == nil)
    }

    @Test func cancelledOrSupersededLookupCannotPublishACompletedRead() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1, correct: 7)
        try add(store, at: 2, correct: 9)
        let request = try #require(goal.home(in: store).comparison)
        let cancelled = Task { @MainActor in
            let score = await request.series()?.previousCorrect
            // Cancel only this task, deterministically between reading and publishing.
            withUnsafeCurrentTask { $0?.cancel() }
            return (score, Task.isCancelled, request.mayPresent(in: store, sceneActive: true))
        }
        let (score, wasCancelled, allowed) = await cancelled.value
        #expect(score == 7)
        #expect(wasCancelled)
        #expect(!allowed)
        #expect(request.mayPresent(in: store, sceneActive: true))

        try add(store, at: 3, correct: 8)
        #expect(!request.mayPresent(in: store, sceneActive: true))
        let replacement = try #require(goal.home(in: store).comparison)
        let previous = await replacement.series()?.previousCorrect
        #expect(previous == 9)
        #expect(replacement.mayPresent(in: store, sceneActive: true))
    }

    @Test func neverSkipsPastUnknownEvidenceOrFallsBackToAnOlderPair() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1)
        try add(store, at: 2)
        try add(store, at: 3, legacy: true)
        let latestUnknown = await goal.home(in: store).comparison?.series()?.previousCorrect
        #expect(latestUnknown == nil)
        try add(store, at: 4)
        let priorUnknown = await goal.home(in: store).comparison?.series()?.previousCorrect
        #expect(priorUnknown == nil)
    }

    @Test func neitherCompletionTieCanBeOrderedByUUID() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1)
        try add(store, at: 2)
        try add(store, at: 2, correct: 8)
        #expect(goal.home(in: store).comparison == nil)
        try add(store, at: 3)
        #expect(goal.home(in: store).comparison == nil)
    }

    @Test func checksOneMoreTimestampAtTheSearchBoundary() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1)
        try add(store, at: 50)
        // Different intervals do not qualify. The oldest retained candidate is number 50.
        let others = try (2..<50).map { second in
            try #require(HistoryEntry(
                id: UUID(), completedAt: date(second), mode: .practice, level: 100, correct: 8
            ))
        }
        try store.importManual(others, expected: store.manualRows())
        let previous = await goal.home(in: store).comparison?.series()?.previousCorrect
        #expect(previous == 5)
        try add(store, at: 1)
        #expect(goal.home(in: store).comparison == nil)
        try add(store, at: 51, level: 100)
        let visible = try #require(store.homePractices())
        #expect(visible.recent == Array(store.entries.prefix(51)))
    }

    @Test func damagedOrLinkedEvidenceCannotRevealAnOlderMatch() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1, correct: 8)
        try add(store, at: 2, correct: 7)
        try add(store, at: 3)
        let request = try #require(goal.home(in: store).comparison)
        let original = await request.series()?.previousCorrect
        #expect(original == 7)
        let prior = store.entries[1]
        let folder = PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
        let file = folder.file(prior.id)
        let data = try Data(contentsOf: file)
        try data.dropLast().write(to: file)
        let damaged = await request.series()?.previousCorrect
        #expect(damaged == nil)
        try (data + Data(repeating: 32, count: 16_385)).write(to: file)
        let oversized = await request.series()?.previousCorrect
        #expect(oversized == nil)
        let copy = root.appending(path: "copy.json")
        try data.write(to: copy)
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: copy)
        let linked = await request.series()?.previousCorrect
        #expect(linked == nil)
    }

    @Test func missingOrOversizedDeviceSummaryBlocksComparison() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        try add(store, at: 1)
        try add(store, at: 3)
        let imported = try #require(HistoryEntry(
            id: UUID(), completedAt: date(2), mode: .practice, level: 200, correct: 6
        ))
        try store.importManual([imported], expected: store.manualRows())
        let previous = await goal.home(in: store).comparison?.series()?.previousCorrect
        #expect(previous == nil)
        try add(store, at: 4)
        let lookup = try #require(goal.home(in: store).comparison)
        let matching = await lookup.series()?.previousCorrect
        #expect(matching == 5)
        let latest = try #require(store.entries.first)
        let device = HistoryFolder(url: root.appending(path: "device"))
        var padded = try JSONEncoder().encode(latest)
        padded.append(Data(repeating: 32, count: 1025))
        try padded.write(to: device.file(latest.id))
        let oversize = await lookup.series()?.previousCorrect
        #expect(oversize == nil)
    }
}
