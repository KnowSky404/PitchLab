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
        VStack(alignment: .leading, spacing: 12) {
            Text("\(listeningText("Practice")) v\(Run.version) · \(run.index + 1) / \(run.count) · \(listeningText("Volume")) \(controls.session.percent ?? 0)%")
                .font(.subheadline.bold()).foregroundStyle(Color.pitchMuted)
            if let set { set.font(.subheadline).foregroundStyle(Color.pitchMuted) }
            (run.phase == .done ? listeningText("Practice complete") : question)
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let result = run.feedback {
                let verdict = listeningText(result.correct ? "Correct" : "Incorrect")
                Text("\(verdict) · \(name(result.target))").font(.headline)
                if !result.correct {
                    Text("\(listeningText("You chose")) · \(name(result.choice))")
                }
                detail(result.target)
            } else {
                listeningText(run.phase == .playing ? "Playing…" : "Choose your answer.")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("gap-status")
        .accessibilityFocused($focus)
        .onChange(of: run.phase, initial: true) { focus = true }

        if run.phase == .done {
            cue
            controls.button(listeningText("Back to instructions"), "reset", .reset)
        } else {
            if run.phase == .next {
                controls.button(listeningText("Play next question"), "next", .more)
            } else {
                ForEach(run.choices, id: \.self) { choice in
                    controls.button(name(choice), "gap-\(choice.rawValue)", .answer(choice))
                        .disabled(run.phase != .ready)
                }
                controls.button(Text("\(listeningText("Replay")) · \(run.replays)/\(Run.replayLimit)"),
                                "replay", .more, secondary: true)
                    .disabled(!run.canReplay)
            }
            controls.button(listeningText("Stop practice"), "stop", .stop, secondary: true)
            listeningText("Output is uncalibrated. Start low and rest if uncomfortable.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
    }
}
