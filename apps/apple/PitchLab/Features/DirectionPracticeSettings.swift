import PitchLabCore
import SwiftUI

struct DirectionPracticeSettings: View {
    @AppStorage(DirectionSetup.preferenceKey) private var preferred = DirectionSetup.fallback

    var body: some View {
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
        } header: {
            Text("Pitch Direction")
        } footer: {
            Text("Smaller intervals are harder to hear. Assessments start at 1,200 cents.", tableName: "DirectionPractice")
        }
    }
}
