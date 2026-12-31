import PitchLabCore
import SwiftUI

struct PitchDistanceView: View {
    private var cue: Text {
        listeningText("Uniform guesses average 50%. Hearing the first pair cross from low to high notes or back can reveal the answer. This exercise cannot measure general pitch ability.")
    }

    private func name(_ pair: WiderPair) -> Text {
        listeningText(pair == .first ? "First pair" : "Second pair")
    }

    var body: some View {
        ListeningPage(title: listeningText("Pitch distance practice"),
                      actions: .init(next: listeningText("Play next question"), stop: listeningText("Stop practice"),
                                     replay: { run in
            Text("\(listeningText("Replay")) · \(run.replays)/\(PitchDistance.replayLimit)")
        })) { (controls: ListeningControls<PitchDistance>) in
            if let run = controls.session.run {
                GapQuestion(run: run, controls: controls, question: listeningText("Which pair has the wider gap?"),
                            cue: cue, name: name) { target in
                    Text("\(name(.first)) · \(target.firstCents) \(listeningText("cents"))")
                    Text("\(name(.second)) · \(target.secondCents) \(listeningText("cents"))")
                }
            } else {
                listeningText("Listen to two pairs. Which spans a wider pitch gap? Ignore whether the notes rise or fall.")
                    .font(.title3.bold())
                VStack(alignment: .leading, spacing: 6) {
                    listeningText("Smaller gap · 300 cents (minor third)")
                    listeningText("Larger gap · 700 cents (perfect fifth)")
                }
                GapInstructions(counts: listeningText("Eight questions. Each pair is wider four times."), cue: cue)
                controls.start { try PitchDistance() }
            }
        }
    }
}
