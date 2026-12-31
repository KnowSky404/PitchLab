import PitchLabCore
import SwiftUI

struct GuidedNotesView: View {
    typealias Controls = ListeningControls<GuidedNotes>
    @State private var choices = GuidedNotes.Choices.two
    @State private var mode = GuidedNotes.Mode.practice
    @AccessibilityFocusState private var focus: Bool

    private func name(_ midi: Int) -> String { (try? Note(midi: midi).name) ?? "—" }
    private func names(_ set: GuidedNotes.Choices) -> String { set.notes.map(name).joined(separator: " / ") }
    private func label(_ mode: GuidedNotes.Mode) -> Text {
        listeningText(mode == .practice ? "Practice" : "Assessment")
    }

    var body: some View {
        ListeningPage(title: listeningText("Guided note identification"),
                      actions: .init(next: listeningText("Play next pair"), stop: listeningText("Stop block"),
                                     replay: { run in
            run.mode == .practice
                ? Text("\(listeningText("Replay")) · \(run.replays)/\(GuidedNotes.replayLimit)") : nil
        })) { (controls: Controls) in
            if let run = controls.session.run {
                active(run, controls)
            } else {
                setup(controls)
            }
        }
    }

    private var tuning: Text { listeningText("Octave 4 · Equal temperament · A4 = 440 Hz") }

    @ViewBuilder private func limits(_ set: GuidedNotes.Choices) -> some View {
        let chance = set == .two ? "50%" : "33⅓%"
        Text("\(listeningText("Expected accuracy for uniform guesses")) · \(chance)")
            .font(.subheadline.bold())
        listeningText("Notes occur equally often. Counting, remembering previews or recognizing a single note can help. This block cannot establish absolute pitch or general ability.")
            .font(.subheadline).foregroundStyle(Color.pitchMuted)
    }

    @ViewBuilder private func setup(_ controls: Controls) -> some View {
        let busy = controls.session.preview != nil
        listeningText("Listen to C4, then a second note. Use the distance from C4 to name the second note.")
            .font(.headline)
        tuning.font(.footnote).foregroundStyle(Color.pitchMuted)
        controls.layout {
            ForEach(GuidedNotes.Choices.allCases, id: \.self) { set in
                controls.option(Text(verbatim: names(set)), set == .two ? "two" : "three", set == choices) {
                    choices = set
                }
            }
        }.disabled(busy)
        VStack(alignment: .leading, spacing: 8) {
            listeningText("Preview one note without scoring").font(.headline)
            listeningText("Output is uncalibrated. Start low and rest if uncomfortable.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
            let set = choices
            LazyVGrid(columns: [GridItem(.adaptive(minimum: controls.stacked ? 140 : 82))]) {
                ForEach([GuidedNotes.reference] + set.notes, id: \.self) { midi in
                    controls.button(Text(verbatim: name(midi)), "preview-\(midi)",
                                    .preview { try set.preview(midi) }, secondary: true)
                }
            }
            .disabled(busy || controls.session.percent == nil)
            if let note = controls.session.preview {
                Text("\(listeningText("Playing…")) \(note.name)")
                controls.button(listeningText("Cancel playback"), "cancel", .stop, secondary: true)
            }
        }
        controls.layout {
            ForEach(GuidedNotes.Mode.allCases, id: \.self) { option in
                controls.option(label(option), option == .practice ? "practice" : "assessment", mode == option) {
                    mode = option
                }
            }
        }.disabled(busy)
        listeningText(mode == .practice
            ? "Each note appears four times. Replay up to twice per question and get immediate feedback."
            : "Each note appears eight times. Listen once per question. Feedback appears only at the end.")
        Text("\(listeningText("Questions")) · \(choices.notes.count * mode.repetitions)").font(.headline)
        limits(choices)
        listeningText("Nothing is saved. Leaving, interruptions or volume changes end the session.")
            .font(.footnote).foregroundStyle(Color.pitchMuted)
        controls.start { [choices, mode] in try GuidedNotes(choices: choices, mode: mode) }
    }

    private func response(_ trial: GuidedNotes.Trial) -> Text {
        let verdict = listeningText(trial.hit ? "Correct" : "Incorrect")
        return Text("\(verdict) · \(listeningText("Target")) \(name(trial.target)) · \(listeningText("You chose")) \(name(trial.answer))")
    }

    @ViewBuilder private func active(_ run: GuidedNotes, _ controls: Controls) -> some View {
        let conditions = Text("\(listeningText("Reference C4")) · \(names(run.choices))")
        let description = Text("\(listeningText("Guided notes")) v\(GuidedNotes.version) · \(label(run.mode)) · \(conditions) · \(listeningText("Volume")) \(controls.session.percent ?? 0)%")
        if let result = run.report {
            VStack(alignment: .leading, spacing: 10) {
                description.font(.subheadline.bold())
                listeningText("Block results").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                listeningText("Nothing is saved.").font(.footnote).foregroundStyle(Color.pitchMuted)
                if run.mode == .practice, let last = run.feedback { response(last) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("guided-status")
            .accessibilityFocused($focus)
            .onChange(of: run.phase, initial: true) { focus = true }
            Text("\(listeningText("Correct answers")) · \(result.correct) / \(result.trials.count)")
                .font(.title3.bold()).accessibilityIdentifier("guided-total")
            controls.button(listeningText("Back to setup"), "reset", .reset)
            report(result, run.choices)
        } else {
            let progress = Text("\(run.answered + (run.phase == .next ? 0 : 1)) / \(run.count) · \(description)")
            ListeningPrompt(progress: progress, question: listeningText("Which note came second?"),
                            phase: run.phase, identifier: "guided-status", focusOnSubmit: run.mode == .assessment)
            controls.layout {
                ForEach(run.choices.notes, id: \.self) { midi in
                    controls.button(Text(verbatim: name(midi)), "note-\(midi)", .answer(midi), secondary: true)
                }
            }
            .disabled(run.phase != .ready)
            if run.mode == .practice, let last = run.feedback {
                ListeningFeedbackPanel(identifier: "guided-feedback") {
                    response(last).font(.headline)
                        .foregroundStyle(last.hit ? Color.pitchPositive : Color.pitchNegative)
                }
            }
        }
    }

    @ViewBuilder private func report(_ result: GuidedNotes.Report, _ set: GuidedNotes.Choices) -> some View {
        tuning.font(.footnote)
        ForEach(result.rows, id: \.target) { row in
            VStack(alignment: .leading, spacing: 6) {
                Text("\(listeningText("Target")) \(name(row.target))").font(.headline)
                Text("\(listeningText("Correct")) \(row.correct)/\(row.total) · \(listeningText("Errors")) \(row.errors)")
                if row.errors > 0 {
                    let mistakes = set.notes.compactMap { note -> String? in
                        guard let n = row.mistakes[note], n > 0 else { return nil }
                        return "\(name(note)) × \(n)"
                    }.joined(separator: " · ")
                    Text("\(listeningText("Mistaken choices")) · \(mistakes)")
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("guided-row-\(row.target)")
        }
        DisclosureGroup {
            ForEach(result.trials.indices, id: \.self) { i in
                Text("\(i + 1) · \(response(result.trials[i]))")
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .accessibilityIdentifier("guided-item-\(i)")
            }
        } label: {
            listeningText("Review answers").frame(minHeight: 44)
        }
        limits(set)
    }
}
