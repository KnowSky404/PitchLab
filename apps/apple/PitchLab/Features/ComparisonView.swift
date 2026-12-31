import PitchLabCore
import SwiftUI

struct ComparisonLink: View {
    var directory = false

    var body: some View {
        NavigationLink {
            ComparisonView()
        } label: {
            if directory {
                TrainingRow(title: Text("Pitch and amplitude", tableName: "Comparison"),
                            hint: Text("Comparison exercises · separate records"), symbol: "waveform.path")
            } else {
                Label {
                    Text("Pitch and amplitude", tableName: "Comparison")
                } icon: {
                    Image(systemName: "waveform.path")
                }
                .frame(minHeight: 44)
            }
        }
        .accessibilityIdentifier("comparison")
    }
}

private struct ComparisonView: View {
    typealias Round = ComparisonRound
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(PracticeFocus.self) private var focus: PracticeFocus?
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("volume") private var volume = 0.35
    @State private var session = ComparisonSession()
    @State private var visible = false
    @State private var focusID = UUID()
    private var gain: Bool { (session.round?.exercise ?? session.exercise) == .gain }
    private var mode: Round.Mode { session.round?.mode ?? session.mode }
    @AccessibilityFocusState private var focused: Bool
    @AccessibilityFocusState private var feedbackFocused: Bool

    private var usesTopTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    private var activeRound: Bool { session.round != nil && session.round?.phase != .done }
    private var pinsControls: Bool { activeRound && height != .compact && !type.isAccessibilitySize }
    private var title: Text { copy("Pitch and amplitude") }
    private var task: Text { gain ? copy("Digital amplitude") : copy("Pitch with varying gain") }
    private var question: Text {
        gain ? copy("Which signal has the larger digital peak?") : copy("Is the second tone higher or lower?")
    }
    private var hint: Text {
        gain ? copy("Both tones are A4 (440 Hz). Compare peaks of 0.08 and 0.16 before master scaling. One tone’s level may reveal the order.")
             : copy("Listen for pitch. Gain may stay the same or change. A fixed rule using gain order alone gets 50% across the block. Either frequency can give extra clues.")
    }
    private var limits: Text {
        copy("Uniform guessing gives 50%. This block alone cannot establish relative pitch ability or a hearing threshold.")
    }
    private var warning: Text {
        copy("Stopping, leaving or changing volume ends this block without a score.")
    }

    private func copy(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Comparison") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if usesTopTabs && !activeRound { title.font(.title.bold()).accessibilityAddTraits(.isHeader) }
                if let round = session.round {
                    if let report = round.report {
                        result(round, report)
                    } else {
                        active(round)
                        if !pinsControls { focusActions(round, stacked: true) }
                        warning.font(.footnote).foregroundStyle(Color.pitchMuted)
                    }
                } else {
                    setup
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .id(session.round?.phase == .done ? 2 : session.round == nil ? 0 : 1)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsControls, let round = session.round {
                VStack(spacing: 0) {
                    Divider().overlay(Color.pitchRule)
                    focusActions(round, stacked: type >= .xxLarge)
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .frame(maxWidth: 620).frame(maxWidth: .infinity)
                }
                .background(Color.pitchSurface)
            }
        }
        .pitchPage()
        .navigationTitle(usesTopTabs && !activeRound ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(activeRound)
        .onAppear { visible = true; refresh(); updateFocus() }
        .onChange(of: activeRound) { updateFocus() }
        .onChange(of: scene) { refresh() }
        .onChange(of: volume) { refresh() }
        .onChange(of: session.revision) { if !activeRound { focused = true } }
        .onDisappear {
            visible = false
            focus?.release(focusID)
            session.leave()
        }
    }

    private func updateFocus() {
        if visible && activeRound { focus?.acquire(focusID) }
        else { focus?.release(focusID) }
    }

    private func refresh() {
        session.update(player: player, active: visible && scene == .active, volume: volume)
    }

    private func control(_ text: Text, _ id: String, _ action: ComparisonSession.Action,
                         primary: Bool = true) -> some View {
        let token = session.revision
        return Button {
            guard visible, scene == .active else { return }
            refresh()
            session.send(action, from: token)
        } label: {
            text.font(.headline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(PitchActionStyle(role: primary ? .primary : .secondary, solid: true))
        .accessibilityIdentifier("compare-" + id)
    }

    private var layout: AnyLayout {
        type.isAccessibilitySize || type >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    private func option(_ label: Text, _ id: String, selected: Bool, action: ComparisonSession.Action) -> some View {
        let token = session.revision
        return Button {
            guard token == session.revision, session.example == nil, session.round == nil else { return }
            session.send(action, from: token)
        } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                label.font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .pitchPanel(corner: 12, selected: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("compare-" + id)
    }

    @ViewBuilder private var setup: some View {
        let busy = session.example != nil
        let token = session.revision
        let difference = Binding(get: { session.difference }, set: { value in
            session.send(.setup(.pitch(value), mode), from: token)
        })
        if session.failed {
            copy("Playback unavailable. Check your audio output and reference level before trying again.")
                .foregroundStyle(Color.pitchNegative).accessibilityIdentifier("compare-error")
        }
        if let missing = session.missing {
            Text("\(copy("Block stopped without a score. Unanswered")) · \(missing)")
                .font(.headline).accessibilityIdentifier("compare-missing").accessibilityFocused($focused)
        }
        copy("Start at low volume. Stop and rest if uncomfortable. Digital amplitude does not establish perceived loudness or sound pressure.")
            .foregroundStyle(Color.pitchMuted)
        VStack(alignment: .leading, spacing: 12) {
            layout {
                option(copy("Pitch with varying gain"), "pitch", selected: !gain,
                       action: .setup(.pitch(session.difference), mode))
                option(copy("Digital amplitude"), "gain", selected: gain, action: .setup(.gain, mode))
            }
            if !gain {
                Picker(selection: difference) {
                    ForEach(Round.Difference.allCases, id: \.self) { value in
                        Text("\(value.rawValue) \(copy("cents"))").tag(value)
                    }
                } label: {
                    copy("Pitch difference")
                }
                .pickerStyle(.menu)
                .frame(minHeight: 44)
                .accessibilityIdentifier("compare-difference")
            }
            layout {
                option(copy("Practice"), "practice", selected: mode == .practice,
                       action: .setup(session.exercise, .practice))
                option(copy("Assessment"), "assessment", selected: mode == .assessment,
                       action: .setup(session.exercise, .assessment))
            }
            question.font(.title3.bold())
            (mode == .practice ? copy("12 pairs. Replay up to 32 times before answering. Feedback after each answer.")
                               : copy("24 pairs. Listen once per pair. Feedback appears only at the end."))
            Group {
                hint
                limits
                warning
                Text("Save only after a complete block. No automatic storage or sync.", tableName: "ComparisonFiles")
            }
            .font(.footnote).foregroundStyle(Color.pitchMuted)
            if let percent = session.percent {
                control(Text("\(copy("Start and play")) · \(percent)%"), "start", .start)
            } else {
                copy("Check the reference level in Settings.").foregroundStyle(Color.pitchNegative)
            }
        }
        .disabled(busy)
        if busy {
            control(copy("Playing… Stop example"), "stop-demo", .stop, primary: false)
        }
        ComparisonFilesLink().disabled(busy)
        VStack(alignment: .leading, spacing: 10) {
            copy("Examples · unscored").font(.headline)
            control(copy("Same A4 · second peak larger"), "demo-gain", .demo(.gain), primary: false)
            layout {
                control(copy("Rise 700 cents"), "demo-700", .demo(.fifth), primary: false)
                control(copy("Rise 1200 cents"), "demo-1200", .demo(.octave), primary: false)
            }
        }
        .disabled(busy)
    }

    private func choice(_ key: Round.Choice) -> Text {
        if gain { return key == .first ? copy("First") : copy("Second") }
        return key == .first ? copy("Higher") : copy("Lower")
    }

    private func conditions(_ round: Round) -> Text {
        let level: Text
        switch round.exercise {
        case .gain: level = Text(verbatim: "A4")
        case .pitch(let step): level = Text("\(step.rawValue) \(copy("cents"))")
        }
        let conduct = round.mode == .practice ? copy("Practice") : copy("Assessment")
        return Text("\(task) v1 · \(conduct) · \(level) · \(copy("Master volume")) \(round.volume)%")
    }

    @ViewBuilder private func active(_ round: Round) -> some View {
        let number = round.answered + (round.phase == .next ? 0 : 1)
        ComparisonPrompt(progress: Text("\(number) / \(round.count) · \(conditions(round))"),
                         question: question, phase: round.phase, assessment: round.mode == .assessment)
        layout {
            control(choice(.first), "first", .answer(.first), primary: false)
            control(choice(.second), "second", .answer(.second), primary: false)
        }
        .disabled(round.phase != .answer)
        if round.mode == .practice, let response = round.feedback {
            feedback(response)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).pitchPanel()
                .accessibilityFocused($feedbackFocused).onAppear { feedbackFocused = true }
        }
    }

    private func focusActions(_ round: Round, stacked: Bool) -> some View {
        let token = session.revision
        let arrangement = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return arrangement {
            Button {
                guard visible, scene == .active else { return }
                refresh()
                session.send(.stop, from: token)
            } label: {
                copy("Stop block").font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.pitchNegative)
            .accessibilityIdentifier("compare-stop")
            if round.phase == .next {
                control(copy("Play next pair"), "next", .more)
            } else if round.mode == .practice {
                control(Text("\(copy("Replay")) · \(round.replays)/32"), "replay", .more, primary: false)
                    .disabled(!round.canReplay)
            } else if !stacked {
                Color.clear.frame(height: 50).frame(maxWidth: .infinity).accessibilityHidden(true)
            }
        }
    }

    private func feedback(_ response: Round.Response, reviewing: Bool = false) -> some View {
        let pair = response.pair
        let hz = FloatingPointFormatStyle<Double>().precision(.fractionLength(2))
        return VStack(alignment: .leading, spacing: 6) {
            Text("\(response.number) · \(response.correct ? copy("Correct") : copy("Incorrect"))").font(.headline)
                .foregroundStyle(response.correct ? Color.pitchPositive : Color.pitchNegative)
            if reviewing {
                let responseTitle = Text("Your answer", tableName: "ComparisonFiles")
                Text("\(responseTitle) · \(choice(response.choice)) · \(response.ms, format: hz) ms")
            }
            Text("\(copy("Correct choice")) · \(choice(response.key))")
            Text("\(pair.firstHz, format: hz) Hz → \(pair.secondHz, format: hz) Hz")
            Text("\(pair.firstPeak, format: hz) → \(pair.secondPeak, format: hz) · \(copy("Replay")) × \(response.replays)")
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(reviewing && response.number == session.round?.feedback?.number
                                  ? "compare-review-last" : "compare-feedback-\(response.number)")
    }

    private func label(_ group: Round.Group) -> Text {
        switch group {
        case .total: return copy("Overall")
        case .truth(let key): return choice(key)
        case .unequal: return copy("Unequal gain")
        case .aligned: return copy("Same direction")
        case .opposed: return copy("Opposite directions")
        case .gain(let order, let key):
            let name = order == .equal ? copy("Equal gain") : order == .rise ? copy("Rising gain") : copy("Falling gain")
            if let key { return Text("\(name) · \(choice(key))") }
            return name
        }
    }

    private func statistic(_ row: Round.Statistic, index: Int) -> some View {
        let pct = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(1))
        return VStack(alignment: .leading, spacing: 6) {
            label(row.group).font(.headline)
            Text("\(row.correct)/\(row.count) · \(row.accuracy, format: pct) · \(row.low, format: pct)–\(row.high, format: pct)")
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare-stat-\(index)")
    }

    @ViewBuilder private func result(_ round: Round, _ report: [Round.Statistic]) -> some View {
        copy("Block results").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("compare-result").accessibilityFocused($focused)
        conditions(round).font(.headline)
        copy("Correct / trials · accuracy · 95% Wilson limits. Descriptive only, assuming independent trials with constant accuracy.")
            .font(.subheadline).foregroundStyle(Color.pitchMuted)
        if let overall = report.first {
            statistic(overall, index: 0)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading).pitchPanel()
        }
        limits.font(.footnote).foregroundStyle(Color.pitchMuted)
        if let row = session.snapshot {
            ComparisonPanel(result: row).id(row.id)
                .padding(16).pitchPanel()
        } else {
            Text("Record unavailable. You can still review this result.", tableName: "ComparisonFiles")
        }
        control(copy("Back to setup"), "reset", .reset, primary: false)
        if let last = round.feedback { feedback(last).padding(16).pitchPanel() }
        DisclosureGroup {
            ForEach(round.completed ?? [], id: \.number) { response in
                feedback(response, reviewing: true).padding(.vertical, 8)
            }
        } label: {
            // A group identifier would override the individual pair identifiers.
            copy("Review pairs").frame(minHeight: 44)
                .accessibilityIdentifier("compare-review")
        }
        ForEach(report.indices.dropFirst(), id: \.self) { index in
            statistic(report[index], index: index)
            Divider()
        }
        hint
    }
}

/// Presentation follows the comparison protocol's own phase. The assessment
/// progress never receives actual answer or accuracy data from the round.
private struct ComparisonPrompt: View {
    let progress: Text
    let question: Text
    let phase: ComparisonRound.Phase
    let assessment: Bool
    @AccessibilityFocusState private var focused: Bool

    private func copy(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Comparison") }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            progress.font(.subheadline.weight(.semibold)).foregroundStyle(Color.pitchMuted)
            VStack(spacing: 10) {
                Image(systemName: "headphones").font(.title2)
                    .foregroundStyle(Color.pitch).accessibilityHidden(true)
                ZStack {
                    copy("Playing…").hidden().accessibilityHidden(true)
                    copy("Answered").hidden().accessibilityHidden(true)
                    copy("Choose your answer").hidden().accessibilityHidden(true)
                    copy(phase == .playing ? "Playing…" : phase == .next ? "Answered" : "Choose your answer")
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.pitchMuted)
                question.font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(18).pitchPanel()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("compare-progress")
        .accessibilityFocused($focused)
        .onChange(of: phase, initial: true) {
            if phase != .next || assessment { focused = true }
        }
    }
}
