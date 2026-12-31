import PitchLabCore
import SwiftUI

struct DirectionView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(PracticeFocus.self) private var focus: PracticeFocus?
    @State private var focusID = UUID()
    @Environment(HistoryStore.self) private var history
    @State private var playback = PracticePlayback()
    @State private var saved = false
    @State private var recentDetailAvailable = false
    @State private var showsRecentDetail = false
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var scene
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("volume") private var volume = 0.35
    @State private var epoch = ContinuousClock.now
    @AppStorage(DirectionSetup.preferenceKey) private var preferredLevel = DirectionSetup.fallback
    @State private var setupState: DirectionSetup
    @State private var round: DirectionRound?
    @State private var setupFailed = false
    @State private var paused: PracticePause?
    @State private var previous = 0
    @State private var pauseFailed = false
    @State private var consentID = UUID()
    @State private var retainedMode: DirectionMode?
    @State private var answerChoice: (scope: UUID, mode: DirectionMode)?
    @State private var requestedAnswers = false
    @State private var savedAnswers = false
    @State private var visible = false
    @State private var attemptStart = ContinuousClock.now
    @State private var writer = AttemptWriter()
    @State private var attemptFailed = false
    @State private var confirmPause = false
    @State private var confirmDiscard = false

    @AccessibilityFocusState private var completionFocused: Bool
    @State private var scroll = ScrollPosition()

    private var level: Int { setupState.level(preference: preferredLevel) }

    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    private var title: Text { Text("Pitch Direction") }

    private var activeRound: Bool {
        guard let round, round.phase != .completed, round.phase != .ended,
              !(round.mode == .assessment && round.phase == .interrupted) else { return false }
        return previous == 0 || previous + round.answered < round.trialCount
    }

    // Avoid a tall fixed footer on compact-height or accessibility layouts.
    // In these cases all actions remain in the same scroll hierarchy.
    private var pinsControls: Bool { activeRound && height != .compact && !type.isAccessibilitySize }

    private func updateFocus() {
        if visible && activeRound { focus?.acquire(focusID) }
        else { focus?.release(focusID) }
    }

    init(practiceLevel: Int? = nil) {
        _setupState = State(initialValue: DirectionSetup(selection: practiceLevel))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if topTabs && !activeRound {
                    title.font(.title.bold()).accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("direction-heading")
                }
                if attemptFailed {
                    Text("Couldn’t update unfinished rounds. Check History for an earlier checkpoint or a full log.", tableName: "Attempts")
                        .foregroundStyle(Color.pitchNegative)
                        .accessibilityIdentifier("attempt-failed")
                }
                if pauseFailed {
                    Text("Check the saved place before trying again. You can still start a new round.", tableName: "PracticePause")
                        .foregroundStyle(Color.pitchNegative)
                }
                if let round {
                    if previous > 0 {
                        Text("Unscored practice", tableName: "PracticePause").font(.headline)
                            .accessibilityIdentifier("pause-unscored")
                    }
                    if previous > 0 && round.answered + previous == round.trialCount {
                        feedback(round)
                        Text("All ten pairs answered. No score was saved.", tableName: "PracticePause")
                            .accessibilityIdentifier("pause-finished")
                        resetButton
                    } else if round.phase == .completed || round.phase == .ended ||
                        (round.phase == .interrupted && round.mode == .assessment) {
                        summary(round)
                    } else {
                        trial(round)
                    }
                } else {
                    setup
                }
            }
            .padding(20)
            .frame(maxWidth: 660)
            .frame(maxWidth: .infinity)
        }
        .scrollPosition($scroll)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsControls, let round {
                VStack(spacing: 0) {
                    Divider().overlay(Color.pitchRule)
                    focusControls(round)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .frame(maxWidth: 660)
                        .frame(maxWidth: .infinity)
                }
                .background(Color.pitchSurface)
            }
        }
        .onChange(of: activeRound) { _, active in
            updateFocus()
            if active {
                scroll.scrollTo(edge: .top)
            } else if visible && scene == .active {
                scroll.scrollTo(edge: .top)
            }
        }
        .onChange(of: previous == 0 && round?.phase == .completed) { _, finished in
            guard finished, visible, scene == .active else { return }
            scroll.scrollTo(edge: .top)
            completionFocused = true
        }
        .pitchPage()
        .navigationTitle(topTabs && !activeRound ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(activeRound)
        .onAppear { visible = true; loadPause(); updateFocus() }
        .alert(Text("Save your place?", tableName: "PracticePause"), isPresented: $confirmPause) {
            Button { pause() } label: { Text("Save and leave", tableName: "PracticePause") }
                .accessibilityIdentifier("pause-save")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Keep only an ID, interval and answered count on this device until you continue or discard. Continue with new pairs and no score. No answers or sounds are saved.", tableName: "PracticePause")
        }
        .alert(Text("Discard your saved place?", tableName: "PracticePause"), isPresented: $confirmDiscard) {
            Button(role: .destructive) { discard() } label: { Text("Discard place", tableName: "PracticePause") }
                .accessibilityIdentifier("pause-remove")
            Button("Cancel", role: .cancel) {}
        }
        .onDisappear {
            visible = false
            focus?.release(focusID)
            playback.revoke()
            resetConsent()
            endRound()
            clearRecentDetail()
        }
        .onChange(of: scene) {
            if scene != .active {
                playback.revoke()
                resetConsent()
                interrupt(leavingForeground: true)
            }
        }
        .onChange(of: history.answerScope) {
            playback.revoke()
            resetConsent()
        }
        .onChange(of: history.allowsAttempt) {
            resetConsent()
            if !history.allowsAttempt { updateAttempt(retire: true) }
        }
        .onChange(of: setupState.mode) { resetConsent() }
        .onChange(of: volume) { playback.revoke(); endRound() }
    }

    private var setup: some View {
        Group {
            Text("Is the second tone higher or lower?")
                .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Text("Turn down your device volume first. Compare pitch, not loudness. Stop if uncomfortable.")
                .font(.subheadline).foregroundStyle(Color.pitchMuted)
            LabeledContent("Reference volume") {
                Text(volume, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            }
            .font(.subheadline)
            .accessibilityIdentifier("setup-volume")
            Picker("Mode", selection: $setupState.mode) {
                Text("Practice").tag(DirectionMode.practice)
                Text("Assessment").tag(DirectionMode.assessment)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("direction-mode")
            if setupState.mode == .practice, let paused {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Saved practice", tableName: "PracticePause").font(.headline)
                    HStack {
                        Text(verbatim: "\(paused.answered) / 10 · \(paused.level)")
                        Text("cents")
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("pause-count")
                    Text("Continue removes this saved place and plays new pairs for the remaining questions. There is no score. Pause again to save another place.", tableName: "PracticePause")
                        .font(.subheadline)
                    Button { resume(paused) } label: {
                        Text("Continue without a score", tableName: "PracticePause").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("pause-resume")
                    Button(role: .destructive) { confirmDiscard = true } label: {
                        Text("Discard place", tableName: "PracticePause").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("pause-discard")
                }
                .padding(16)
                .pitchPanel()
            }
            Text(setupState.mode == .practice
                 ? "10 pairs. Replay as needed and check each answer."
                 : "20 pairs. Listen once per pair. Results appear only at the end.")
                .font(.subheadline)
                .accessibilityIdentifier("mode-description")
            VStack(alignment: .leading, spacing: 12) {
                Text("Pitch difference").font(.headline)
                Text("Start with 1,200 cents (one octave). Smaller differences are harder to hear.")
                    .font(.subheadline).foregroundStyle(Color.pitchMuted)
                let count = type.isAccessibilitySize ? 1 : (type >= .xxLarge ? 3 : 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), spacing: 10) {
                    ForEach(DirectionRound.levels, id: \.self) { value in
                        interval(value)
                    }
                }
            }
            if setupFailed {
                Text("Couldn’t prepare this round. Choose a different interval.")
                    .foregroundStyle(Color.pitchNegative)
            }
            if history.answerScope != nil || history.allowsAttempt {
                Text("Optional storage").font(.headline).accessibilityAddTraits(.isHeader)
            }
            if let scope = history.answerScope {
                answerPermission(scope: scope, mode: setupState.mode, consent: consentID)
            }
            if history.allowsAttempt {
                let consent = consentID
                let mode = setupState.mode
                Toggle(isOn: Binding(get: { retainedMode == mode }, set: { enabled in
                    guard scene == .active, round == nil, consentID == consent,
                          history.allowsAttempt, setupState.mode == mode else { return }
                    retainedMode = enabled ? mode : nil
                })) {
                    Text(mode == .practice ? "Keep progress if this round ends early"
                         : "Keep counts if this assessment ends early", tableName: "Attempts")
                }
                .id(mode.rawValue)
                .accessibilityIdentifier(mode == .practice ? "keep-attempt" : "keep-assessment")
                Text(mode == .practice
                     ? "Only completed rounds count. Keep an ID, start time, elapsed time, mode, interval and counts on this device until deleted in History. No answers, sync or resume. Up to 32 unfinished rounds."
                     : "For this assessment only. Keep an ID, start time, elapsed time, difficulty, status and counts on this device until deleted in History. No answers, score, sync, export or resume. Up to 32 unfinished assessments.", tableName: "Attempts")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
            } else {
                Text("Only completed rounds are added to History.")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
            }
            primary(setupState.mode == .practice ? "Start practice" : "Start assessment",
                    icon: "play.fill", id: "start-round", action: start)
        }
    }

    @ViewBuilder
    private func answerPermission(scope: UUID, mode: DirectionMode, consent: UUID) -> some View {
        Toggle(isOn: Binding(get: { answerChoice?.scope == scope && answerChoice?.mode == mode }, set: { enabled in
            guard visible, scene == .active, round == nil, consentID == consent,
                  history.answerScope == scope, setupState.mode == mode else { return }
            answerChoice = enabled ? (scope, mode) : nil
        })) {
            Text(mode == .practice ? "Save answers for this practice" : "Save answers for this assessment",
                 tableName: "DirectionAnswers")
        }
        .id("answers-" + mode.rawValue)
        .accessibilityIdentifier("keep-answers")
        Text("Only after an uninterrupted finish. Keep pairs, answers, response times, replays and playback settings on this device. Up to 50 rounds per mode. No audio or automatic sync. Plaintext export to Files requires separate permission later.", tableName: "DirectionAnswers")
            .font(.footnote).foregroundStyle(Color.pitchMuted)
    }

    private func interval(_ value: Int) -> some View {
        let selected = level == value
        return Button {
            setupState.selection = value
        } label: {
            VStack(spacing: 4) {
                Text(verbatim: String(value)).font(.headline.monospacedDigit())
                Text("cents").font(.caption)
            }
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 56)
            .pitchPanel(corner: 12, selected: selected)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("interval-\(value)")
    }

    @ViewBuilder
    private func trial(_ session: DirectionRound) -> some View {
        VStack(spacing: 10) {
            HStack {
                conditions(session)
                Spacer()
                Text(verbatim: "\(previous + session.index) / \(session.trialCount)")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .accessibilityIdentifier("trial-number")
            }
            ProgressView(value: Double(previous + session.answered), total: Double(session.trialCount))
                .accessibilityLabel("Answers submitted")
        }
        VStack(spacing: 10) {
            Image(systemName: "headphones")
                .font(.title2).foregroundStyle(Color.pitch)
                .accessibilityHidden(true)
            // Stable status slot; hidden neutral text has no answer data and
            // never appears in the accessibility tree. Changes do not move
            // the prompt/answers after a response.
            ZStack {
                Text("Playback interrupted. Replay the same pair to continue.")
                    .hidden().accessibilityHidden(true)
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
            .font(.subheadline.weight(.medium))
            .foregroundStyle(Color.pitchMuted)
            Text("Is the second tone higher or lower?")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(20)
        .pitchPanel()
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            choice(.higher)
            choice(.lower)
        }
        .disabled(session.phase != .waiting)
        if session.phase == .answered && session.mode == .practice {
            feedback(session)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .pitchPanel()
        }
        if !pinsControls {
            focusControls(session)
        }
        if session.mode == .practice, session.phase == .answered, paused == nil {
            Button { confirmPause = true } label: {
                Text("Pause for later", tableName: "PracticePause").frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("pause-practice")
        }
    }

    private func focusControls(_ session: DirectionRound) -> some View {
        let layout = type.isAccessibilitySize || height == .compact
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button(action: { endRound(cancellingPlayback: true) }) {
                Text("End round")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.pitchNegative)
            .accessibilityIdentifier("end-round")
            if session.phase == .answered {
                primary("Play next pair", icon: "play.fill", id: "next-pair") {
                    guard round?.phase == .answered else { return }
                    guard previous + session.answered < session.trialCount else { return }
                    round?.next()
                    play()
                }
            } else if session.phase == .playing {
                Button(action: { interrupt() }) {
                    Label("Stop playback", systemImage: "stop.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(PitchActionStyle(role: .secondary))
                .accessibilityIdentifier("stop-pair")
            } else if session.canPlay {
                primary("Replay this pair", icon: "arrow.counterclockwise", id: "replay-pair") { play() }
            } else {
                // Preserve a stable footer footprint without a misleading
                // disabled Replay/Next affordance during an assessment.
                Color.clear.frame(height: 50).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
    }

    private func choice(_ response: DirectionAnswer) -> some View {
        Button {
            guard visible, scene == .active, round?.phase == .waiting else { return }
            round?.answer(response, now: now)
            if previous == 0, let round, round.phase == .completed {
                saved = history.record(round, id: playback.id, playback: playback)
                if saved {
                    if requestedAnswers, let entry = history.entries.first(where: { $0.id == playback.id }) {
                        savedAnswers = history.deviceAnswers(entry) != nil
                    }
                    updateAttempt(retire: true)
                } else {
                    attemptFailed = writer.checkpoint != nil || attemptFailed
                    writer = AttemptWriter()
                }
                recentDetailAvailable = round.mode == .practice
            } else {
                updateAttempt()
            }
        } label: {
            Label(response == .higher ? "Higher" : "Lower",
                  systemImage: response == .higher ? "arrow.up" : "arrow.down")
                .font(.title3.bold())
                .frame(maxWidth: .infinity, minHeight: 54)
        }
        .buttonStyle(PitchActionStyle(role: .secondary))
        .accessibilityIdentifier(response == .higher ? "higher" : "lower")
    }

    @ViewBuilder
    private func feedback(_ session: DirectionRound) -> some View {
        if let answer = session.feedback {
            VStack(alignment: .leading, spacing: 8) {
                Label(answer.correct ? "Correct" : "Incorrect",
                      systemImage: answer.correct ? "checkmark.circle.fill" : "xmark.circle")
                    .font(.headline)
                    .foregroundStyle(answer.correct ? Color.pitchPositive : Color.pitchNegative)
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
                    .foregroundStyle(Color.pitchMuted)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("direction-feedback")
        }
    }

    @ViewBuilder
    private func summary(_ session: DirectionRound) -> some View {
        conditions(session)
        if previous > 0 {
            Text("Practice stopped. No score was saved.", tableName: "PracticePause")
            LabeledContent("Answers submitted", value: String(previous + session.answered))
        } else if let result = session.result {
            VStack(spacing: 12) {
                if session.mode == .practice {
                    Text("Practice complete")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($completionFocused)
                        .accessibilityIdentifier("practice-complete")
                } else {
                    Text("Round complete").font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($completionFocused)
                }
                Text(verbatim: "\(result.correct) / \(result.answered)")
                    .font(.largeTitle.bold().monospacedDigit())
                    .accessibilityIdentifier("correct-count")
                Text("Correct answers")
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .pitchPanel()
            if saved {
                Label("Score saved in History", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color.pitchPositive)
                    .accessibilityIdentifier("history-save-success")
            } else {
                Text("Could not save this round on this device.")
                    .foregroundStyle(Color.pitchNegative)
                    .accessibilityIdentifier("history-save-error")
            }
            LabeledContent("Accuracy") {
                Text(result.accuracy, format: .percent.precision(.fractionLength(0)))
                    .foregroundStyle(Color.pitchInk)
            }
            if let timing = DirectionPracticeTiming(mode: session.mode, result: result) {
                PracticeTimingRows(timing: timing)
            } else {
                LabeledContent("Average response time") {
                    Text(verbatim: result.meanMs.formatted(.number.precision(.fractionLength(0))) + " ms")
                        .foregroundStyle(Color.pitchInk)
                }
            }
            if let count = session.retriedPairCount {
                LabeledContent("Pairs retried", value: count.formatted())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Pairs retried"))
                    .accessibilityValue(Text(count, format: .number))
                    .accessibilityIdentifier("practice-retried-pairs")
                Text("Each response is timed from the end of the last playback of that pair.")
                    .font(.footnote)
                    .foregroundStyle(Color.pitchMuted)
            }
            if requestedAnswers && saved {
                Text(savedAnswers ? "Answers saved in History on this device." : "Only the score was saved. The round was interrupted or local answer storage was unavailable or full.",
                     tableName: "DirectionAnswers")
                    .font(.footnote)
                    .accessibilityIdentifier(savedAnswers ? "answers-saved" : "answers-unavailable")
            }
            resetButton
            if session.mode == .practice {
                Divider()
                VStack(alignment: .leading, spacing: 12) {
                    Text("Last pair")
                        .font(.title3.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("practice-last-pair")
                    feedback(session)
                    if let direction = session.practiceFinishDirection {
                        Text(direction == .higher
                             ? "If you like, gently hum upward in a comfortable range without matching the notes, and stop if uncomfortable."
                             : "If you like, gently hum downward in a comfortable range without matching the notes, and stop if uncomfortable.")
                            .foregroundStyle(Color.pitchMuted)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("practice-hum")
                    }
                }
                if recentDetailAvailable, let trials = session.completedPracticeTrials {
                    recentTrialReview(trials)
                }
            } else {
                Text("Chance is 50%. This score describes these 20 pairs and does not establish a hearing threshold.")
                    .font(.subheadline)
            }
        } else {
            Text(session.phase == .interrupted ? "Assessment interrupted" : "Round ended")
                .font(.title.bold())
                .accessibilityIdentifier("round-ended")
            Text(session.status == .invalid ? "Invalid round" : "Abandoned round", tableName: "RoundStatus")
                .font(.headline)
                .accessibilityIdentifier("round-status")
            Text("Unanswered pairs are not mistakes. No score was recorded.")
            Text("Valid pairs: \(session.validPairs) · Invalid pairs: \(session.invalidPairs)", tableName: "RoundStatus")
                .accessibilityIdentifier("round-validity")
            LabeledContent("Answers submitted", value: String(session.answered))
            LabeledContent("Unanswered", value: String(session.omissions))
        }
        if previous > 0 || session.result == nil { resetButton }
    }

    private var resetButton: some View {
        primary("Choose a new round", icon: "arrow.counterclockwise", id: "reset-round") {
            clearRecentDetail()
            previous = 0
            round = nil
            loadPause()
        }
    }

    private func clearRecentDetail() {
        playback = PracticePlayback()
        recentDetailAvailable = false
        showsRecentDetail = false
    }

    @ViewBuilder
    private func recentTrialReview(_ trials: [DirectionRound.PracticeTrial]) -> some View {
        Button {
            showsRecentDetail.toggle()
        } label: {
            HStack {
                Text("Review this practice round").font(.headline)
                Spacer()
                Image(systemName: showsRecentDetail ? "chevron.up" : "chevron.down")
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(showsRecentDetail ? "Expanded" : "Collapsed"))
        .accessibilityIdentifier("practice-trial-review")
        if showsRecentDetail {
            Text("This review belongs to the current round. Recent offline practice details may also be available in History on this device.")
                .font(.footnote)
                .foregroundStyle(Color.pitchMuted)
                .accessibilityIdentifier("practice-trial-disclosure")
            ForEach(trials) { trial in
                let answer = trial.feedback
                VStack(alignment: .leading, spacing: 6) {
                    Label("Trial \(trial.id)", systemImage: answer.correct ? "checkmark.circle" : "xmark.circle")
                        .font(.headline)
                    Text(answer.correct ? "Correct" : "Incorrect")
                    Text("Your answer: \(answerText(answer.response))")
                    Text("Expected answer: \(answerText(answer.direction))")
                    LabeledContent("Frequency pair (Hz)") {
                        let hz = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(2))
                        Text(verbatim: "\(trial.pair.firstHz.formatted(hz)) → \(trial.pair.secondHz.formatted(hz))")
                    }
                    LabeledContent("Signed interval (cents)") {
                        Text(answer.signedCents, format: .number.sign(strategy: .always()))
                    }
                    LabeledContent("Response time (ms)") {
                        Text(answer.responseTimeMs.rounded(), format: .number.precision(.fractionLength(0)))
                    }
                    LabeledContent("Replays") {
                        Text(answer.replayCount, format: .number)
                    }
                }
                .padding(16)
                .pitchPanel()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("practice-review-trial-\(trial.id)")
            }
        }
    }

    private func answerText(_ answer: DirectionAnswer) -> Text {
        answer == .higher ? Text("Higher") : Text("Lower")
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
        .buttonStyle(PitchActionStyle(solid: true))
        .accessibilityIdentifier(id)
    }

    private var now: Double {
        let elapsed = epoch.duration(to: .now).components
        return Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15
    }

    private func loadPause() {
        do {
            paused = try history.practicePause.load()
            pauseFailed = false
        } catch {
            paused = nil
            pauseFailed = true
        }
    }

    private func pause() {
        guard scene == .active, let round,
              let place = PracticePause(round: round, previous: previous, id: playback.id) else { return }
        do {
            try history.practicePause.save(place) {
                updateAttempt(retire: true)
                self.round = nil
                previous = 0
                clearRecentDetail()
            }
            paused = place
            pauseFailed = false
        } catch ManualError.uncertain {
            loadPause()
            pauseFailed = true
        } catch { pauseFailed = true }
    }

    private func discard() {
        guard scene == .active, let paused else { return }
        do {
            try history.practicePause.consume(paused)
            self.paused = nil
            pauseFailed = false
        } catch { pauseFailed = true }
    }

    private func resume(_ place: PracticePause) {
        guard scene == .active, round == nil, paused == place, setupState.mode == .practice else { return }
        do {
            let remaining = try DirectionRound(mode: .practice, level: place.level)
            try history.practicePause.consume(place)
            resetConsent()
            paused = nil
            previous = place.answered
            playback = PracticePlayback()
            round = remaining
            pauseFailed = false
            play()
        } catch { pauseFailed = true }
    }

    private func resetConsent() {
        consentID = UUID()
        answerChoice = nil
        retainedMode = nil
    }

    private func start() {
        guard visible, scene == .active, round == nil else { return }
        writer = AttemptWriter()
        let optedIn = retainedMode == setupState.mode && history.allowsAttempt
        let permission = answerChoice.flatMap {
            $0.scope == history.answerScope && $0.mode == setupState.mode ? $0.scope : nil
        }
        resetConsent()
        attemptFailed = false
        do {
            requestedAnswers = permission != nil
            savedAnswers = false
            playback = permission.map { PracticePlayback(retaining: setupState.mode, in: $0) } ?? PracticePlayback()
            saved = false
            round = try DirectionRound(mode: setupState.mode, level: level)
            setupFailed = false
            play(beginCheckpoint: optedIn)
        } catch {
            setupFailed = true
        }
    }

    // Only the first play of an explicitly opted-in new round may insert.
    // A retry replaces the same checkpoint. A completed score or saved
    // bookmark retires it and never inherits this authorization.
    private func updateAttempt(begin: Bool = false, retire: Bool = false) {
        let checkpoint = writer.checkpoint
        guard let round, begin || checkpoint != nil,
              checkpoint == nil || checkpoint?.id == playback.id else { return }
        if begin { attemptStart = .now }
        let next = retire || !history.allowsAttempt ? nil : DirectionAttempt(
            round, id: playback.id, started: checkpoint?.started ?? Int64(Date.now.timeIntervalSince1970),
            elapsed: attemptStart.duration(to: .now).components.seconds, for: round.mode
        )
        do {
            try writer.update(next, begin: begin, in: history.attempts(for: round.mode))
        } catch {
            attemptFailed = true
        }
    }

    private func play(beginCheckpoint: Bool = false) {
        guard scene == .active, let token = round?.play(), let active = round else { return }
        let id = playback.id
        updateAttempt(begin: beginCheckpoint)
        let pair = active.current
        let signalLevel = volume
        #if DEBUG
        playback.observe(active, volume: signalLevel, simulated: SilentDirectionPlayback.session != nil)
        #else
        playback.observe(active, volume: signalLevel)
        #endif
        player.playPair(firstHz: pair.firstHz, secondHz: pair.secondHz, volume: signalLevel) { success in
            guard playback.id == id, round?.phase == .playing else { return }
            round?.finish(token: token, success: success, now: now)
            // A stale completion cannot advance a newer replay.
            if round?.phase != .playing { updateAttempt() }
        }
    }

    private func interrupt(leavingForeground: Bool = false) {
        if leavingForeground, round?.mode == .assessment, round?.phase == .answered {
            // Waiting for Next is still a live assessment, even though no pair is playing.
            endRound()
            return
        }
        guard round?.phase == .playing || round?.phase == .waiting else { return }
        round?.interrupt(leavingForeground: leavingForeground)
        player.stop()
        updateAttempt()
    }

    private func endRound(cancellingPlayback: Bool = false) {
        guard let session = round, session.phase != .completed, session.phase != .ended else { return }
        round?.end(cancellingPlayback: cancellingPlayback)
        if session.phase == .playing { player.stop() }
        updateAttempt()
    }
}

extension DirectionRound {
    /// Only a final, answered practice pair can supply a direction. Never use the learner's guess.
    var practiceFinishDirection: DirectionAnswer? {
        guard mode == .practice, phase == .completed, status == .completed,
              answered == DirectionMode.practice.trialCount, invalidPairs == 0 else { return nil }
        return feedback?.direction
    }
}
