import SwiftUI

struct PracticeGoalView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(HistoryStore.self) private var history
    @AppStorage(DirectionPracticeGoal.preferenceKey) private var target = DirectionPracticeGoal.fallback

    var body: some View {
        let goal = DirectionPracticeGoal(target)
        let latest: DirectionPracticeGoal.Latest = phase == .active ? goal.latest(in: history) : .unavailable
        VStack(alignment: .leading, spacing: 6) {
            Text("Pitch Direction goal · \(goal.fraction, format: .percent)", tableName: "DirectionPractice")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("practice-goal-title")
            switch latest {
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
                Text(met ? "This round meets your current goal." : "This round is below your current goal.",
                     tableName: "DirectionPractice")
                    .privacySensitive()
                    .accessibilityIdentifier("practice-goal-verdict")
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}
