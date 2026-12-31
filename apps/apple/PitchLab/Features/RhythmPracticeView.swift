import PitchLabCore
import SwiftUI

struct RhythmPracticeView: View {
    typealias Run = RhythmPractice
    typealias Controls = ListeningControls<Run>
    let kind: Run.Kind
    @AccessibilityFocusState private var focus: Bool

    private var title: Text { listeningText(kind == .beat ? "Beat practice" : "Rhythm patterns") }
    private var question: Text {
        listeningText(kind == .beat ? "Was the fifth pulse early or late?" : "Do the rhythms match?")
    }
    private var cue: Text {
        switch kind {
        case .beat:
            listeningText("Uniform guesses average 50%. The last gap and the wait before you can answer can give clues. Counting earlier answers can also help. Device timing varies.")
        case .patterns:
            listeningText("Uniform guesses average 50%. A close pair in just one group means the rhythms differ. Counting previous answers can also help.")
        }
    }

    private func label(_ choice: Run.Choice) -> Text {
        switch choice {
        case .early: listeningText("Early")
        case .late: listeningText("Late")
        case .same: listeningText("Same")
        case .different: listeningText("Different")
        }
    }

    var body: some View {
        ListeningPage(title: title,
                      actions: .init(next: listeningText("Play next question"), stop: listeningText("Stop practice"),
                                     replay: { run in
            Text("\(listeningText("Replay")) · \(run.replays)/\(Run.replayLimit)")
        })) { (controls: Controls) in
            if let run = controls.session.run {
                practice(run, controls)
            } else {
                instructions
                controls.start { try Run(kind: kind) }
            }
        }
    }

    @ViewBuilder private var instructions: some View {
        switch kind {
        case .beat:
            listeningText("Listen to four steady pulses. Keep counting in your head. Does the fifth pulse come before or after the beat?")
                .font(.title3.bold())
            listeningText("At 90 beats per minute, the fifth pulse comes a quarter beat early or late. Just listen. No tapping required.")
            listeningText("Eight questions, four early and four late.").font(.headline)
        case .patterns:
            listeningText("Listen to two groups of four pulses with an extra beat between groups. Do the rhythms match?")
                .font(.title3.bold())
            listeningText("At 90 beats per minute, each group is steady or has a third pulse half a beat late, bringing the last two closer together.")
            listeningText("Eight questions, four matches and four differences.").font(.headline)
        }
        listeningText("Replay each question up to twice. Check your answer after responding.")
        VStack(alignment: .leading, spacing: 10) {
            cue
            listeningText("Practice only. No measure of rhythm skill, total score or saved result. Leaving, switching tabs or changing volume ends practice.")
            listeningText("Output is uncalibrated. Start low and rest if uncomfortable.")
        }
        .font(.subheadline).foregroundStyle(Color.pitchMuted)
    }

    @ViewBuilder private func practice(_ run: Run, _ controls: Controls) -> some View {
        let progress = Text("\(listeningText("Practice")) v\(Run.version) · \(run.index + 1) / \(Run.count) · \(Run.bpm) BPM · \(listeningText("Volume")) \(controls.session.percent ?? 0)%")
        if run.phase == .done {
            VStack(alignment: .leading, spacing: 12) {
                progress.font(.subheadline.bold()).foregroundStyle(Color.pitchMuted)
                listeningText("Practice complete").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                listeningText("Nothing is saved.").font(.footnote).foregroundStyle(Color.pitchMuted)
                response(run)
            }
            .padding(18).pitchPanel()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("rhythm-status")
            .accessibilityFocused($focus)
            .onChange(of: run.phase, initial: true) { focus = true }
            controls.button(listeningText("Back to instructions"), "reset", .reset)
            cue
        } else {
            ListeningPrompt(progress: progress, question: question, phase: run.phase, identifier: "rhythm-status")
            controls.layout {
                ForEach(run.kind.choices, id: \.self) { choice in
                    controls.button(label(choice), choice.rawValue, .answer(choice), secondary: true)
                }
            }
            .disabled(run.phase != .ready)
            if run.feedback != nil {
                ListeningFeedbackPanel(identifier: "rhythm-feedback") { response(run) }
            }
        }
    }

    @ViewBuilder private func response(_ run: Run) -> some View {
        if let result = run.feedback {
            let verdict = listeningText(result.correct ? "Correct" : "Incorrect")
            Text("\(verdict) · \(label(result.explanation.target))").font(.headline)
                .foregroundStyle(result.correct ? Color.pitchPositive : Color.pitchNegative)
            explanation(result.explanation)
        }
    }

    @ViewBuilder private func explanation(_ detail: Run.Explanation) -> some View {
        switch detail {
        case .beat(let early):
            listeningText(early
                ? "The fifth pulse came a quarter beat early. The last gap was three quarters of a beat."
                : "The fifth pulse came a quarter beat late. The last gap was one and a quarter beats.")
            PulseDiagram(beats: [0, 1, 2, 3, early ? 3.75 : 4.25], probe: true)
            listeningText("Dots show the pulses. The dashed line marks the expected fifth beat.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        case .patterns(let first, let second):
            group(listeningText("First group"), first)
            group(listeningText("Second group"), second)
            listeningText("Dots show pulses. Vertical lines mark beats.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
    }

    @ViewBuilder private func group(_ name: Text, _ pattern: Run.Pattern) -> some View {
        let description = listeningText(pattern == .steady
            ? "Steady, one beat between pulses."
            : "Third pulse half a beat late, half a beat between the last two.")
        Text("\(name.bold()) · \(description)")
        PulseDiagram(beats: pattern.beats, probe: false)
    }
}

/// Static feedback only. The adjacent text describes every timing difference.
private struct PulseDiagram: View {
    let beats: [Double]
    let probe: Bool

    var body: some View {
        Canvas { context, size in
            let unit = max(0, size.width - 24) / (probe ? 4.4 : 3)
            let mid = size.height / 2
            var line = Path()
            line.move(to: CGPoint(x: 12, y: mid))
            line.addLine(to: CGPoint(x: size.width - 12, y: mid))
            context.stroke(line, with: .color(.secondary), lineWidth: 1)
            for tick in (probe ? [4] : [0, 1, 2, 3]) {
                var marker = Path()
                let x = 12 + CGFloat(tick) * unit
                marker.move(to: CGPoint(x: x, y: 1))
                marker.addLine(to: CGPoint(x: x, y: size.height - 1))
                context.stroke(marker, with: .color(.secondary),
                               style: StrokeStyle(lineWidth: 2, dash: probe ? [4, 3] : []))
            }
            for (i, beat) in beats.enumerated() {
                let special = i == (probe ? 4 : 2)
                let radius: CGFloat = special ? 7 : 5
                let x = 12 + CGFloat(beat) * unit
                let dot = CGRect(x: x - radius, y: mid - radius, width: 2 * radius, height: 2 * radius)
                context.fill(Path(ellipseIn: dot), with: .color(special ? .pitch : .primary))
            }
        }
        .frame(height: 36)
        .accessibilityHidden(true)
    }
}
