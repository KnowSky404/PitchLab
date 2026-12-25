import PitchLabCore
import SwiftUI

struct DirectionPracticeSettings: View {
    @AppStorage(DirectionSetup.preferenceKey) private var preferred = DirectionSetup.fallback
    @AppStorage(DirectionPracticeGoal.preferenceKey) private var target = DirectionPracticeGoal.fallback

    var body: some View {
        let goal = DirectionPracticeGoal(target)
        Section {
            Picker(selection: Binding(
                get: { DirectionSetup.practiceLevel(preferred) },
                set: { preferred = $0 }
            )) {
                ForEach(DirectionRound.levels, id: \.self) { level in
                    Text("\(level) cents").tag(level)
                }
            } label: {
                Text("Default practice difficulty", tableName: "DirectionPractice")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("default-practice-difficulty")
            .pitchRow()
            Picker(selection: Binding(
                get: { DirectionPracticeGoal(target).percent },
                set: { target = $0 }
            )) {
                ForEach(goal.choices, id: \.self) { percent in
                    Text(Double(percent) / 100, format: .percent).tag(percent)
                }
            } label: {
                Text("Practice goal", tableName: "DirectionPractice")
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("practice-goal-picker")
            .pitchRow()
        } header: {
            Text("Pitch Direction")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Smaller intervals are harder to hear. Assessments start at 1,200 cents.", tableName: "DirectionPractice")
                Text("Meet your goal in two comparable practices on this device for a suggestion on Home. Difficulty never changes automatically.",
                     tableName: "DirectionPractice")
            }
        }
    }
}
