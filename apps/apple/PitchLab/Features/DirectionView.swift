import PitchLabCore
import SwiftUI

struct DirectionView: View {
    @Environment(HistoryStore.self) private var history
    @State private var roundID = UUID()
    @State private var saved = false
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("volume") private var volume = 0.35
    @State private var epoch = ContinuousClock.now
    @State private var mode = DirectionMode.practice
    @State private var level = 1200
    @State private var round: DirectionRound?
    @State private var setupFailed = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let round {
                    if round.phase == .completed || round.phase == .ended ||
                        (round.phase == .interrupted && round.mode == .assessment) {
                        summary(round)
                    } else {
                        trial(round)
                    }
                } else {
                    setup
                }
            }
            .padding(22)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Pitch Direction")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { endRound() }
        .onChange(of: scene) { if scene != .active { interrupt() } }
        .onChange(of: volume) { endRound() }
    }

    private var setup: some View {
        Group {
            Text("Is the second tone higher or lower?")
                .font(.title.bold())
            Text("Turn down your device volume first. Compare pitch, not loudness. Stop if uncomfortable.")
                .foregroundStyle(Color.primary.opacity(0.7))
            Picker("Mode", selection: $mode) {
                Text("Practice").tag(DirectionMode.practice)
                Text("Assessment").tag(DirectionMode.assessment)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("direction-mode")
            .onChange(of: mode) { level = 1200 }
            Text(mode == .practice
                 ? "10 pairs. Replay as needed and check each answer."
                 : "20 pairs. Listen once per pair. Results appear only at the end.")
                .font(.subheadline)
                .accessibilityIdentifier("mode-description")
            VStack(alignment: .leading, spacing: 12) {
                Text("Pitch difference").font(.headline)
                Text("Start with 1,200 cents (one octave). Smaller differences are harder to hear.")
                    .font(.subheadline).foregroundStyle(Color.primary.opacity(0.7))
                let count = type.isAccessibilitySize ? 1 : (type >= .xxLarge ? 3 : 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), spacing: 10) {
                    ForEach(DirectionRound.levels, id: \.self) { value in
                        interval(value)
                    }
                }
            }
            if setupFailed {
                Text("Couldn’t prepare this round. Choose a different interval.")
            }
            primary(mode == .practice ? "Start practice" : "Start assessment",
                    icon: "play.fill", id: "start-round", action: start)
            Text("Only completed rounds are added to History.")
                .font(.footnote).foregroundStyle(Color.primary.opacity(0.7))
        }
    }

    private func interval(_ value: Int) -> some View {
        let selected = level == value
        return Button {
            level = value
        } label: {
            VStack(spacing: 4) {
                Text(verbatim: String(value)).font(.headline.monospacedDigit())
                Text("cents").font(.caption)
            }
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(selected ? Color.pitch.opacity(0.14) : Color(uiColor: .secondarySystemBackground),
                        in: .rect(cornerRadius: 12))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 12).strokeBorder(Color.pitch, lineWidth: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("interval-\(value)")
    }

    @ViewBuilder
    private func trial(_ session: DirectionRound) -> some View {
        VStack(spacing: 12) {
            HStack {
                conditions(session)
                Spacer()
                Text(verbatim: "\(session.index) / \(session.trialCount)")
                    .monospacedDigit()
                    .accessibilityIdentifier("trial-number")
            }
            ProgressView(value: Double(session.answered), total: Double(session.trialCount))
                .accessibilityLabel("Answers submitted")
        }
        VStack(spacing: 16) {
            Image(systemName: "headphones")
                .font(.largeTitle).foregroundStyle(Color.pitch)
                .accessibilityHidden(true)
            Text("Is the second tone higher or lower?")
                .font(.title2.bold())
            switch session.phase {
            case .playing:
                Text("Listening… Wait for both tones.")
                    .accessibilityIdentifier("playing-pair")
            case .waiting:
                Text("Choose your answer.")
                    .accessibilityIdentifier("awaiting-answer")
            case .answered:
                Text("Answer submitted.")
                    .accessibilityIdentifier("submitted")
            case .interrupted:
                Text("Playback interrupted. Replay the same pair to continue.")
                    .accessibilityIdentifier("pair-interrupted")
            default:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(Color.pitch.opacity(0.09), in: .rect(cornerRadius: 22))

        if session.phase == .answered {
            feedback(session)
            primary("Play next pair", icon: "play.fill", id: "next-pair") {
                guard round?.phase == .answered else { return }
                round?.next()
                play()
            }
        } else {
            let layout = type.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 12))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                choice(.higher)
                choice(.lower)
            }
            .disabled(session.phase != .waiting)
            if session.phase == .playing {
                Button(action: interrupt) {
                    Label("Stop playback", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("stop-pair")
            } else if session.canPlay {
                primary("Replay this pair", icon: "arrow.counterclockwise", id: "replay-pair", action: play)
            }
        }
        Button(action: endRound) {
            Text("End round")
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .accessibilityIdentifier("end-round")
    }

    private func choice(_ response: DirectionAnswer) -> some View {
        Button {
            guard round?.phase == .waiting else { return }
            round?.answer(response, now: now)
            if let round, round.phase == .completed {
                saved = history.record(round, id: roundID)
            }
        } label: {
            Label(response == .higher ? "Higher" : "Lower",
                  systemImage: response == .higher ? "arrow.up" : "arrow.down")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier(response == .higher ? "higher" : "lower")
    }

    @ViewBuilder
    private func feedback(_ session: DirectionRound) -> some View {
        if let answer = session.feedback {
            VStack(alignment: .leading, spacing: 8) {
                Label(answer.correct ? "Correct" : "Incorrect",
                      systemImage: answer.correct ? "checkmark.circle.fill" : "xmark.circle")
                    .font(.headline)
                Text(answer.direction == .higher ? "The second tone was higher." : "The second tone was lower.")
                HStack {
                    Text(verbatim: (answer.signedCents > 0 ? "+" : "") + String(answer.signedCents))
                    Text("cents")
                }
                .monospacedDigit()
                let pair = session.current
                let hz = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
                Text(verbatim: "\(pair.firstHz.formatted(hz)) Hz → \(pair.secondHz.formatted(hz)) Hz")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Color.primary.opacity(0.7))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("direction-feedback")
        }
    }

    @ViewBuilder
    private func summary(_ session: DirectionRound) -> some View {
        conditions(session)
        if let result = session.result {
            VStack(spacing: 12) {
                Text("Round complete").font(.title2.bold())
                Text(verbatim: "\(result.correct) / \(result.answered)")
                    .font(.largeTitle.bold().monospacedDigit())
                    .accessibilityIdentifier("correct-count")
                Text("Correct answers")
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(Color.pitch.opacity(0.09), in: .rect(cornerRadius: 22))
            LabeledContent("Accuracy") {
                Text(result.accuracy, format: .percent.precision(.fractionLength(0)))
                    .foregroundStyle(.primary)
            }
            LabeledContent("Average response time") {
                Text(verbatim: result.meanMs.formatted(.number.precision(.fractionLength(0))) + " ms")
                    .foregroundStyle(.primary)
            }
            if let count = session.retriedPairCount {
                LabeledContent("Pairs retried", value: count.formatted())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Pairs retried"))
                    .accessibilityValue(Text(count, format: .number))
                    .accessibilityIdentifier("practice-retried-pairs")
                Text("Each response is timed from the end of the last playback of that pair.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !saved {
                Text("Could not save this round on this device.")
                    .accessibilityIdentifier("history-save-error")
            }
            if session.mode == .practice {
                Text("Last pair").font(.headline)
                feedback(session)
            } else {
                Text("Chance is 50%. This score describes these 20 pairs and does not establish a hearing threshold.")
                    .font(.subheadline)
            }
        } else {
            Text(session.phase == .interrupted ? "Assessment interrupted" : "Round ended")
                .font(.title.bold())
                .accessibilityIdentifier("round-ended")
            Text("Unanswered pairs are not mistakes. No score was recorded.")
            LabeledContent("Answers submitted", value: String(session.answered))
            LabeledContent("Unanswered", value: String(session.omissions))
        }
        primary("Choose a new round", icon: "arrow.counterclockwise", id: "reset-round") {
            round = nil
        }
    }

    private func conditions(_ session: DirectionRound) -> some View {
        HStack {
            Text(session.mode == .practice ? "Practice" : "Assessment")
            Text(verbatim: "· \(session.level)")
            Text("cents")
        }
        .font(.subheadline.bold())
        .accessibilityElement(children: .combine)
    }

    private func primary(_ title: LocalizedStringKey, icon: String, id: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.borderedProminent)
        .foregroundStyle(Color(uiColor: .systemBackground))
        .accessibilityIdentifier(id)
    }

    private var now: Double {
        let elapsed = epoch.duration(to: .now).components
        return Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    }

    private func start() {
        guard round == nil else { return }
        do {
            roundID = UUID()
            saved = false
            round = try DirectionRound(mode: mode, level: level)
            setupFailed = false
            play()
        } catch {
            setupFailed = true
        }
    }

    private func play() {
        guard scene == .active, let token = round?.play(), let pair = round?.current else { return }
        player.playPair(firstHz: pair.firstHz, secondHz: pair.secondHz, volume: volume) { success in
            round?.finish(token: token, success: success, now: now)
        }
    }

    private func interrupt() {
        guard round?.phase == .playing || round?.phase == .waiting else { return }
        round?.interrupt()
        player.stop()
    }

    private func endRound() {
        guard let session = round, session.phase != .completed, session.phase != .ended else { return }
        round?.end()
        if session.phase == .playing { player.stop() }
    }
}
