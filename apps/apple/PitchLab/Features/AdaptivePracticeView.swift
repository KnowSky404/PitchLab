import PitchLabCore
import SwiftUI

struct AdaptivePracticeView: View {
    typealias Controls = ListeningControls<AdaptivePractice>
    @AccessibilityFocusState private var focus: Bool

    var body: some View {
        ListeningPage(title: listeningText("Adaptive pitch practice"),
                      actions: .init(next: listeningText("Play next pair"),
                                     stop: listeningText("Stop practice"))) { (controls: Controls) in
            if let run = controls.session.run {
                question(run, controls)
            } else {
                questionTitle
                listeningText("Start 100 cents apart. Listen once per pair. Two correct answers in a row narrow the gap. One miss widens it. Each attempted change resets the streak.")
                Text("\(listeningText("Gaps in cents")) · 10 · 25 · 50 · 100 · 200 · 400")
                    .font(.subheadline.bold())
                listeningText("Up to 16 pairs. Three blocked changes end the run without a suggestion.")
                caveat
                controls.start { AdaptivePractice() }
            }
        }
    }

    private var questionTitle: some View {
        listeningText("Is the second tone higher or lower?").font(.title2.bold()).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var caveat: some View {
        listeningText("Uniform guesses average 50%. A single frequency can give clues. This practice cannot measure a hearing threshold or ability.")
        listeningText("Equal digital gain. Loudness is uncalibrated. Start low and rest if uncomfortable.")
            .font(.subheadline).foregroundStyle(Color.pitchMuted)
        listeningText("Nothing is saved. Leaving, interruptions or volume changes end the session.")
            .font(.footnote).foregroundStyle(Color.pitchMuted)
    }

    private func gap(_ cents: Int) -> Text { Text("\(cents) \(listeningText("cents"))") }

    @ViewBuilder private func question(_ run: AdaptivePractice, _ controls: Controls) -> some View {
        let pos = run.position
        let number = pos.count + (run.feedback == nil ? 1 : 0)
        let progress = Text("\(number) / \(AdaptivePractice.limit) · \(listeningText("Volume")) \(controls.session.percent ?? 0)%")
        if run.phase == .done {
            VStack(alignment: .leading, spacing: 12) {
                progress.font(.subheadline.bold()).foregroundStyle(Color.pitchMuted)
                listeningText("Practice complete").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                listeningText("Nothing is saved.").font(.footnote).foregroundStyle(Color.pitchMuted)
                outcome(run)
            }
            .padding(18).pitchPanel()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("adaptive-status")
            .accessibilityFocused($focus)
            .onChange(of: run.phase, initial: true) { focus = true }
            controls.button(listeningText("Back to instructions"), "reset", .reset)
            caveat
        } else {
            ListeningPrompt(progress: progress, question: listeningText("Is the second tone higher or lower?"),
                            phase: run.phase, identifier: "adaptive-status")
            controls.layout {
                controls.button(listeningText("Higher"), "higher", .answer(.higher), secondary: true)
                controls.button(listeningText("Lower"), "lower", .answer(.lower), secondary: true)
            }
            .disabled(run.phase != .ready)
            if run.feedback != nil {
                ListeningFeedbackPanel(identifier: "adaptive-feedback") { outcome(run) }
            }
        }
    }

    @ViewBuilder private func outcome(_ run: AdaptivePractice) -> some View {
        let pos = run.position
        if let last = run.feedback {
            listeningText(last.hit ? "Correct" : "Incorrect").font(.headline)
                .foregroundStyle(last.hit ? Color.pitchPositive : Color.pitchNegative)
            let truth = listeningText(last.direction == .higher ? "Higher" : "Lower")
            Text("\(listeningText("Second tone")) · \(truth) · \(gap(last.gap))")
            if pos.stop == .boundary {
                listeningText("Three changes were blocked. Practice ended without a suggestion. Take a break.")
                    .font(.headline).accessibilityIdentifier("adaptive-boundary")
            } else if let next = pos.suggestion {
                Text("\(listeningText("Practice finished. Suggested next gap")) · \(gap(next))")
                    .font(.headline).accessibilityIdentifier("adaptive-suggestion")
            } else {
                if last.blocked { listeningText("At the edge. The gap stays the same.") }
                else if pos.streak { listeningText("One more correct answer will try a narrower gap.") }
                Text("\(listeningText("Next gap")) · \(gap(pos.gap))").font(.headline)
            }
        }
    }
}
