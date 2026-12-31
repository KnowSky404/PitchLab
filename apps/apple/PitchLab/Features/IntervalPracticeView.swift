import PitchLabCore
import SwiftUI

struct IntervalPracticeView: View {
    @State private var options = RisingInterval.Options.two

    private var cue: Text {
        listeningText("The starting note varies. An extreme second note or counting previous intervals can give clues. This exercise cannot measure general pitch ability.")
    }

    private func name(_ choice: RisingInterval) -> Text {
        let title = switch choice {
        case .minorThird: listeningText("Smaller · Minor third")
        case .perfectFourth: listeningText("Middle · Perfect fourth")
        case .perfectFifth: listeningText("Larger · Perfect fifth")
        }
        return Text("\(title) · \(choice.rawValue) \(listeningText("semitones"))")
    }

    var body: some View {
        ListeningPage(title: listeningText("Interval practice"),
                      actions: .init(next: listeningText("Play next question"), stop: listeningText("Stop practice"),
                                     replay: { run in
            Text("\(listeningText("Replay")) · \(run.replays)/\(IntervalPractice.replayLimit)")
        })) { (controls: ListeningControls<IntervalPractice>) in
            if let run = controls.session.run {
                GapQuestion(run: run, controls: controls, question: listeningText("How far did the pitch rise?"),
                            cue: cue, name: name, set: listeningText(run.count == 8 ? "Two choices" : "Three choices")) { target in
                    Text("\(target.rawValue * 100) \(listeningText("cents"))")
                    StepDiagram(steps: target.rawValue)
                    listeningText("Each step is one semitone. Filled dots mark the two notes.")
                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                }
            } else {
                let set = options
                listeningText("An interval is the distance between two notes. Listen to a rising pair and name the jump.")
                    .font(.title3.bold())
                listeningText("Equal temperament · A4 = 440 Hz").font(.subheadline)
                controls.layout {
                    controls.option(listeningText("Two choices"), "two", set == .two) {
                        if set != .two {
                            controls.session.dismissSetupNotice()
                            options = .two
                        }
                    }
                    controls.option(listeningText("Three choices"), "three", set == .three) {
                        if set != .three {
                            controls.session.dismissSetupNotice()
                            options = .three
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(set.intervals, id: \.self) { step in
                        Text("\(name(step)) · \(step.rawValue * 100) \(listeningText("cents"))")
                    }
                }
                GapInstructions(counts: listeningText(set == .two
                    ? "Eight questions, four per interval. Uniform guesses average 50%."
                    : "Twelve questions, four per interval. Uniform guesses average 33⅓%."), cue: cue)
                controls.start { try IntervalPractice(options: set) }
            }
        }
    }
}

/// The surrounding status already states the signed step count and cents.
private struct StepDiagram: View {
    let steps: Int

    var body: some View {
        GeometryReader { proxy in
            let unit = max(0, proxy.size.width - 20) / 7
            ZStack(alignment: .leading) {
                Capsule().fill(Color.pitchMuted.opacity(0.35)).frame(width: 7 * unit, height: 2)
                Capsule().fill(Color.pitch).frame(width: CGFloat(steps) * unit, height: 4)
                ForEach(0...7, id: \.self) { i in
                    let marked = i == 0 || i == steps
                    let radius: CGFloat = marked ? 9 : 5
                    Circle().fill(marked ? Color.pitch : Color(uiColor: .systemBackground))
                        .overlay(Circle().stroke(Color.primary, lineWidth: 1))
                        .frame(width: radius * 2, height: radius * 2)
                        .offset(x: CGFloat(i) * unit - radius)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: proxy.size.height)
        }
        .frame(height: 32)
        .accessibilityHidden(true)
    }
}
