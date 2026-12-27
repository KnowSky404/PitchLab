import SwiftUI

struct PracticeGoalView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(HistoryStore.self) private var history
    @AppStorage(DirectionPracticeGoal.preferenceKey) private var target = DirectionPracticeGoal.fallback

    @State private var selectedGap: Int?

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
                #if DEBUG && targetEnvironment(simulator)
                if let sample = PracticeComparison.Series.silentExample, let decision = goal.advice(for: sample) {
                    Text(verbatim: "UI TEST · 9/10 + 10/10")
                        .accessibilityIdentifier("goal-example")
                    PracticeAdvice(goal: goal, series: sample, decision: decision) {
                        guard phase == .active, selectedGap == nil else { return }
                        selectedGap = decision.next
                    }
                }
                #endif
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
                PracticeGoalFeedback(goal: goal, level: level, met: met, comparison: home.comparison,
                                     selectedGap: $selectedGap)
                    .id(home.comparison)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .navigationDestination(item: $selectedGap) { level in
            DirectionView(practiceLevel: level)
        }
    }
}

/// Identity changes on new evidence, visibility changes or local detail deletion.
/// Keep only the verified series and its common settings, never an account row or trial.
private struct PracticeGoalFeedback: View {
    let goal: DirectionPracticeGoal
    let level: Int
    let met: Bool
    let comparison: PracticeComparison?
    @Binding var selectedGap: Int?
    @AppStorage(DirectionPracticeGoal.preferenceKey) private var target = DirectionPracticeGoal.fallback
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
            if let series, let comparison, let ticket = activeRead, let decision = goal.advice(for: series) {
                PracticeAdvice(goal: goal, series: series, decision: decision) {
                    guard selectedGap == nil, activeRead == ticket, goal.percent == DirectionPracticeGoal(target).percent,
                          comparison.mayPresent(in: history, sceneActive: phase == .active) else { return }
                    selectedGap = decision.next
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

    private func reset() {
        activeRead = nil
        series = nil
    }
}

private struct PracticeAdvice: View {
    let goal: DirectionPracticeGoal
    let series: PracticeComparison.Series
    let decision: DirectionPracticeGoal.Advice
    let select: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Aim for at least \(goal.minimumCorrect) correct out of \(goal.total).", tableName: "DirectionPractice")
                .accessibilityIdentifier("advice-minimum")
            Text("Previous on this device at the same interval and app volume · \(series.previousCorrect) of \(goal.total) correct",
                 tableName: "DirectionPractice")
                .monospacedDigit()
                .accessibilityIdentifier("practice-goal-previous")
            Text(decision.previousMet ? "Previous round met this goal." : "Previous round fell below this goal.",
                 tableName: "DirectionPractice")
                .accessibilityIdentifier("advice-previous-verdict")
            Text("\(series.level) cents · App volume \(series.volume, format: .percent.precision(.fractionLength(0...4))) · 110–880 Hz",
                 tableName: "DirectionPractice")
                .monospacedDigit()
                .accessibilityIdentifier("advice-conditions")
            reason.fontWeight(.medium)
                .accessibilityIdentifier("practice-goal-suggestion")
            Text("Practice guidance only. Replays and listening conditions can differ. Only the interval will be preselected.",
                 tableName: "DirectionPractice")
                .font(.footnote)
                .foregroundStyle(Color.pitchMuted)
            Button(action: select) {
                Text("Try \(decision.next) cents", tableName: "DirectionPractice")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(PitchActionStyle(role: .secondary))
            .accessibilityIdentifier("advice-try")
        }
        .privacySensitive()
    }

    private var reason: Text {
        if !decision.bothMet {
            Text("At least one round fell below your goal. Try the same interval again.", tableName: "DirectionPractice")
        } else if decision.next == series.level {
            Text("Both rounds met your goal. Keep practicing at \(series.level) cents, the smallest preset.",
                 tableName: "DirectionPractice")
        } else {
            Text("Both rounds met your goal. Try a smaller interval of \(decision.next) cents next time.",
                 tableName: "DirectionPractice")
        }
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
