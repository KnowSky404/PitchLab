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

    enum Latest: Equatable {
        case unavailable, empty
        case practice(completed: Date, level: Int, correct: Int, met: Bool)
    }

    @MainActor
    func latest(in history: HistoryStore) -> Latest {
        // On a cold start the store can still say local while consent awaits verification.
        if history.enabled && (!history.usingCloudArchive || history.status != .reconciled) {
            return .unavailable
        }
        return latest(status: history.status, storageError: history.storageError, newestFirst: history.entries)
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
