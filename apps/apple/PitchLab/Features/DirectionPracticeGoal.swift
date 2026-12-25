import Foundation
import PitchLabCore

/// A current device preference. It is never a score or a stored condition of a past round.
struct DirectionPracticeGoal {
    static let preferenceKey = DirectionSetup.scopedKey("directionPracticeGoalPercent")
    static let fallback = 90
    let percent: Int

    init(_ stored: Int) {
        percent = (60...100).contains(stored) ? stored : Self.fallback
    }

    var choices: [Int] { Set([60, 70, 80, 90, 100, percent]).sorted() }
    var fraction: Double { Double(percent) / 100 }
    var total: Int { DirectionMode.practice.trialCount }
    var minimumCorrect: Int { (total * percent + 99) / 100 }

    enum Suggestion: Equatable {
        case smaller(Int), stay(Int)
    }

    /// Use only the prior count accepted by the current comparison. A changed
    /// target re-evaluates both scores without selecting or persisting a level.
    func suggestion(level: Int, latestMet: Bool, verifiedPrevious: Int?) -> Suggestion? {
        let levels = DirectionRound.levels
        guard latestMet, let verifiedPrevious, (minimumCorrect...total).contains(verifiedPrevious),
              let index = levels.firstIndex(of: level) else { return nil }
        guard index + 1 < levels.count else { return .stay(level) }
        return .smaller(levels[index + 1])
    }

    enum Latest: Equatable {
        case unavailable, empty
        case practice(completed: Date, level: Int, correct: Int, met: Bool)
    }

    struct Home {
        let latest: Latest
        let comparison: PracticeComparison?
        static let unavailable = Home(latest: .unavailable, comparison: nil)
    }

    @MainActor
    func home(in history: HistoryStore) -> Home {
        guard let snapshot = history.homePractices() else { return .unavailable }
        let latest = self.latest(status: history.status, storageError: history.storageError, newestFirst: snapshot.recent)
        return Home(latest: latest, comparison: snapshot.comparison)
    }

    // Never retain a row or consult history while its visibility is uncertain.
    @MainActor
    func latest(
        status: HistoryStore.Status, storageError: Bool, newestFirst: @autoclosure () -> [HistoryEntry]
    ) -> Latest {
        guard !storageError, status == .local || status == .reconciled else { return .unavailable }
        guard let row = newestFirst().first(where: { $0.mode == .practice }) else { return .empty }
        return .practice(
            completed: row.completedAt, level: row.level, correct: row.correct,
            met: row.correct * 100 >= percent * row.total
        )
    }
}
