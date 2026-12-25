import Foundation
import Testing
@testable import PitchLab

@MainActor
struct DirectionPracticeGoalTests {
    @Test func followsWebTargetOptionsAndRoundsUpToWholeAnswers() {
        #expect(DirectionPracticeGoal.fallback == 90)
        for invalid in [Int.min, 59, 101, Int.max] {
            #expect(DirectionPracticeGoal(invalid).percent == 90)
        }
        #expect(DirectionPracticeGoal(90).choices == [60, 70, 80, 90, 100])
        #expect(DirectionPracticeGoal(89).choices == [60, 70, 80, 89, 90, 100])
        for percent in 60...100 {
            let goal = DirectionPracticeGoal(percent)
            #expect(goal.percent == percent)
            #expect(goal.minimumCorrect == Int(ceil(Double(percent) / 10)))
        }
    }

    @Test func offersExactlyOneSmallerPresetOrStaysAtTheFloor() {
        let goal = DirectionPracticeGoal(90)
        for (current, next) in [(1200, 700), (700, 400), (400, 200), (200, 100),
                                (100, 50), (50, 25), (25, 10)] {
            #expect(goal.suggestion(level: current, latestMet: true, verifiedPrevious: 9) == .smaller(next))
        }
        #expect(goal.suggestion(level: 10, latestMet: true, verifiedPrevious: 10) == .stay(10))
        #expect(goal.suggestion(level: 10, latestMet: false, verifiedPrevious: 10) == nil)
        #expect(goal.suggestion(level: 10, latestMet: true, verifiedPrevious: 8) == nil)
        #expect(goal.suggestion(level: 15, latestMet: true, verifiedPrevious: 10) == nil)
        for previous in [nil, -1, 0, 8, 11] as [Int?] {
            #expect(goal.suggestion(level: 200, latestMet: true, verifiedPrevious: previous) == nil)
        }
    }

    @Test func usesOnlyTheLatestPracticeAndTheCurrentGoal() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let assessment = try #require(HistoryEntry(
            id: UUID(), completedAt: date.addingTimeInterval(1), mode: .assessment, level: 25, correct: 20
        ))
        let practice = try #require(HistoryEntry(id: UUID(), completedAt: date, mode: .practice, level: 10, correct: 9))
        let older = try #require(HistoryEntry(
            id: UUID(), completedAt: date.addingTimeInterval(-1), mode: .practice, level: 10, correct: 10
        ))
        func compare(_ percent: Int, _ rows: [HistoryEntry]) -> DirectionPracticeGoal.Latest {
            DirectionPracticeGoal(percent).latest(status: .local, storageError: false, newestFirst: rows)
        }
        #expect(compare(90, []) == .empty)
        #expect(compare(90, [assessment]) == .empty)
        for percent in [60, 89, 90, 95, 100] {
            let actual = compare(percent, [assessment, practice, older])
            #expect(actual == .practice(completed: date, level: 10, correct: 9, met: percent <= 90))
        }
    }

    @Test func unavailableHistoryIsNeitherReadNorReportedAsEmpty() {
        func forbidden() -> [HistoryEntry] {
            Issue.record("Read rows before verifying visibility")
            return []
        }
        for status in [HistoryStore.Status.checking, .pending, .changed, .invalid, .unavailable, .local, .reconciled] {
            let storageError = status == .local || status == .reconciled
            let result = DirectionPracticeGoal(90).latest(
                status: status, storageError: storageError, newestFirst: forbidden()
            )
            #expect(result == .unavailable)
        }
    }
}
