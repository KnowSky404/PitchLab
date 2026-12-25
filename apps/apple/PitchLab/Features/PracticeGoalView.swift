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
                PracticeGoalFeedback(goal: goal, level: level, met: met, comparison: home.comparison)
                    .id(home.comparison)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Identity changes on new evidence, visibility changes or local detail deletion.
/// Only verified dates and counts live in view state, never an account row or trial.
private struct PracticeGoalFeedback: View {
    let goal: DirectionPracticeGoal
    let level: Int
    let met: Bool
    let comparison: PracticeComparison?
    @Environment(\.scenePhase) private var phase
    @Environment(HistoryStore.self) private var history
    @State private var activeRead: UUID?
    @State private var series: PracticeComparison.Series?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(met ? "This round meets your current goal." : "This round is below your current goal.",
                 tableName: "DirectionPractice")
                .privacySensitive()
                .accessibilityIdentifier("practice-goal-verdict")
            if let series, comparison != nil {
                let previous = series.previousCorrect
                Text("Previous on this device at the same interval and app volume · \(previous) of \(goal.total) correct",
                     tableName: "DirectionPractice")
                    .foregroundStyle(Color.pitchMuted)
                    .monospacedDigit()
                    .privacySensitive()
                    .accessibilityIdentifier("practice-goal-previous")
                if let suggestion = goal.suggestion(level: level, latestMet: met, verifiedPrevious: previous) {
                    advice(suggestion)
                        .fontWeight(.medium)
                        .privacySensitive()
                        .accessibilityIdentifier("practice-goal-suggestion")
                }
                PracticeSeriesView(series: series, level: level, total: goal.total)
            }
        }
        .task(id: phase) {
            guard let comparison, phase == .active, !Task.isCancelled else { return }
            let ticket = UUID()
            activeRead = ticket
            guard let verified = await comparison.series(), activeRead == ticket,
                  comparison.mayPresent(in: history, sceneActive: phase == .active) else { return }
            series = verified
        }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onDisappear { reset() }
    }

    private func advice(_ suggestion: DirectionPracticeGoal.Suggestion) -> Text {
        switch suggestion {
        case .smaller(let next):
            Text("Both rounds met your goal. Try a smaller interval of \(next) cents next time.",
                 tableName: "DirectionPractice")
        case .stay(let current):
            Text("Both rounds met your goal. Keep practicing at \(current) cents, the smallest preset.",
                 tableName: "DirectionPractice")
        }
    }

    private func reset() {
        activeRead = nil
        series = nil
    }
}

private struct PracticeSeriesView: View {
    let series: PracticeComparison.Series
    let level: Int
    let total: Int

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                Text("Up to five practices on this device at the same interval and app volume, oldest first. Listening conditions can vary.",
                     tableName: "DirectionPractice")
                    .font(.footnote)
                    .foregroundStyle(Color.pitchMuted)
                ForEach(series.chronological, id: \.completedAt) { point in
                    let accuracy = Double(point.correct) / Double(total)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(point.completedAt, format: .dateTime.year().month().day().hour().minute().second())
                            .font(.footnote)
                            .foregroundStyle(Color.pitchMuted)
                        Text("\(accuracy, format: .percent) · \(point.correct) of \(total) correct",
                             tableName: "DirectionPractice")
                            .monospacedDigit()
                        ProgressView(value: accuracy)
                            .accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("practice-series-point")
                }
            }
            .padding(.vertical, 6)
        } label: {
            Text("Recent accuracy · \(level) cents", tableName: "DirectionPractice")
                .frame(minHeight: 44)
        }
        .tint(Color.pitch)
        .privacySensitive()
    }
}
