import PitchLabCore
import SwiftUI

struct GapInstructions: View {
    let counts: Text
    let cue: Text

    var body: some View {
        counts.font(.headline)
        listeningText("Replay each question up to twice. Check your answer after responding.")
        VStack(alignment: .leading, spacing: 10) {
            cue
            listeningText("Practice only. No total or saved results. Leaving, switching tabs or changing volume ends the block.")
            listeningText("Output is uncalibrated. Start low and rest if uncomfortable.")
        }
        .font(.subheadline).foregroundStyle(Color.pitchMuted)
    }
}

struct GapQuestion<Choice: RawRepresentable & Hashable & Sendable, Detail: View>: View where Choice.RawValue == Int {
    typealias Run = GapPractice<Choice>
    let run: Run
    let controls: ListeningControls<Run>
    let question: Text
    let cue: Text
    let name: (Choice) -> Text
    var set: Text? = nil
    @ViewBuilder let detail: (Choice) -> Detail
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        let progress = Text("\(listeningText("Practice")) v\(Run.version) · \(run.index + 1) / \(run.count) · \(listeningText("Volume")) \(controls.session.percent ?? 0)%")
        if run.phase == .done {
            VStack(alignment: .leading, spacing: 12) {
                progress.font(.subheadline.bold()).foregroundStyle(Color.pitchMuted)
                if let set { set.font(.subheadline).foregroundStyle(Color.pitchMuted) }
                listeningText("Practice complete").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                listeningText("Nothing is saved.").font(.footnote).foregroundStyle(Color.pitchMuted)
                response
            }
            .padding(18).pitchPanel()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gap-status")
            .accessibilityFocused($focus)
            .onChange(of: run.phase, initial: true) { focus = true }
            controls.button(listeningText("Back to instructions"), "reset", .reset)
            cue
        } else {
            ListeningPrompt(progress: progress, question: question, phase: run.phase,
                            identifier: "gap-status", detail: set)
            ForEach(run.choices, id: \.self) { choice in
                controls.button(name(choice), "gap-\(choice.rawValue)", .answer(choice), secondary: true)
                    .disabled(run.phase != .ready)
            }
            if run.feedback != nil {
                ListeningFeedbackPanel(identifier: "gap-feedback") { response }
            }
        }
    }

    @ViewBuilder private var response: some View {
        if let result = run.feedback {
            let verdict = listeningText(result.correct ? "Correct" : "Incorrect")
            Text("\(verdict) · \(name(result.target))").font(.headline)
                .foregroundStyle(result.correct ? Color.pitchPositive : Color.pitchNegative)
            if !result.correct {
                Text("\(listeningText("You chose")) · \(name(result.choice))")
            }
            detail(result.target)
        }
    }
}
