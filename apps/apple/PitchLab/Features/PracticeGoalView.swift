import SwiftUI

struct PracticeGoalView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(HistoryStore.self) private var history
    @AppStorage(DirectionPracticeGoal.preferenceKey) private var target = DirectionPracticeGoal.fallback

    var body: some View {
        let goal = DirectionPracticeGoal(target)
        let home: DirectionPracticeGoal.Home = phase == .active ? goal.home(in: history) : .unavailable
        VStack(alignment: .leading, spacing: 6) {
            Text("Pitch Direction goal · \(goal.fraction, format: .percent)", tableName: "DirectionPractice")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("practice-goal-title")
            switch home.latest {
            case .unavailable:
                Text("Latest practice unavailable. Check History for details.", tableName: "DirectionPractice")
                    .accessibilityIdentifier("practice-goal-unavailable")
            case .empty:
                Text("Aim for at least \(goal.minimumCorrect) correct out of \(goal.total).", tableName: "DirectionPractice")
                    .accessibilityIdentifier("practice-goal-aim")
            case let .practice(completed, level, correct, met):
                Text("Latest Apple practice · \(completed, format: .dateTime.year().month().day().hour().minute())",
                     tableName: "DirectionPractice")
                    .foregroundStyle(Color.pitchMuted)
                    .privacySensitive()
                Text("\(level) cents · \(correct) of \(goal.total) correct", tableName: "DirectionPractice")
                    .monospacedDigit()
                    .privacySensitive()
                    .accessibilityIdentifier("practice-goal-score")
                PracticeGoalFeedback(met: met, total: goal.total, comparison: home.comparison)
                    .id(home.comparison)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Identity changes on new evidence, visibility changes or local detail deletion.
/// Only the verified count lives in view state, never an account row or trial.
private struct PracticeGoalFeedback: View {
    let met: Bool
    let total: Int
    let comparison: PracticeComparison?
    @Environment(\.scenePhase) private var phase
    @Environment(HistoryStore.self) private var history
    @State private var activeRead: UUID?
    @State private var previous: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(met ? "This round meets your current goal." : "This round is below your current goal.",
                 tableName: "DirectionPractice")
                .privacySensitive()
                .accessibilityIdentifier("practice-goal-verdict")
            if let previous {
                Text("Previous on this device at the same interval and app volume · \(previous) of \(total) correct",
                     tableName: "DirectionPractice")
                    .foregroundStyle(Color.pitchMuted)
                    .monospacedDigit()
                    .privacySensitive()
                    .accessibilityIdentifier("practice-goal-previous")
            }
        }
        .task(id: phase) {
            guard let comparison, phase == .active, !Task.isCancelled else { return }
            let ticket = UUID()
            activeRead = ticket
            guard let score = await comparison.previousCorrect(), activeRead == ticket,
                  comparison.mayPresent(in: history, sceneActive: phase == .active) else { return }
            previous = score
        }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onDisappear { reset() }
    }

    private func reset() {
        activeRead = nil
        previous = nil
    }
}
