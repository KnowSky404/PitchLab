import PitchLabCore
import SwiftUI

func listeningText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Listening") }

struct PitchPracticeLinks: View {
    var body: some View {
        NavigationLink {
            AdaptivePracticeView()
        } label: {
            TrainingRow(title: listeningText("Adaptive pitch practice"), hint: Text("Adjust the interval as you practice · unscored"), symbol: "slider.horizontal.3")
        }
        .accessibilityIdentifier("adaptive")
        Divider().overlay(Color.pitchRule)
        NavigationLink {
            GuidedNotesView()
        } label: {
            TrainingRow(title: listeningText("Guided note identification"), hint: Text("Identify notes using a reference tone"), symbol: "music.note")
        }
        .accessibilityIdentifier("guided")
        Divider().overlay(Color.pitchRule)
        NavigationLink {
            PitchDistanceView()
        } label: {
            TrainingRow(title: listeningText("Pitch distance practice"), hint: Text("Compare the distance between tones"), symbol: "arrow.left.and.right")
        }
        .accessibilityIdentifier("distance")
        Divider().overlay(Color.pitchRule)
        NavigationLink {
            IntervalPracticeView()
        } label: {
            TrainingRow(title: listeningText("Interval practice"), hint: Text("Identify an interval by listening"), symbol: "music.note.list")
        }
        .accessibilityIdentifier("intervals")
    }
}

struct RhythmPracticeLinks: View {
    var body: some View {
        NavigationLink {
            RhythmPracticeView(kind: .beat)
        } label: {
            TrainingRow(title: listeningText("Beat practice"), hint: Text("Judge whether the fifth beat is early or late"), symbol: "metronome")
        }
        .accessibilityIdentifier("beat")
        Divider().overlay(Color.pitchRule)
        NavigationLink {
            RhythmPracticeView(kind: .patterns)
        } label: {
            TrainingRow(title: listeningText("Rhythm patterns"), hint: Text("Compare two rhythm patterns"), symbol: "waveform")
        }
        .accessibilityIdentifier("patterns")
    }
}

/// Presentation-only action labels. Each run still owns the authoritative
/// replay availability, transition rules, and stop/omission semantics.
struct ListeningFocusActions<Run: ListeningRun> {
    let next: Text
    let stop: Text
    var replay: (Run) -> Text? = { _ in nil }
}

/// Common neutral prompt. Feedback belongs below the stable answer rows,
/// never in this card during an assessment.
struct ListeningPrompt: View {
    let progress: Text
    let question: Text
    let phase: ListeningPhase
    let identifier: String
    var detail: Text? = nil
    var focusOnSubmit = false
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            progress.font(.subheadline.weight(.semibold)).foregroundStyle(Color.pitchMuted)
            if let detail { detail.font(.subheadline).foregroundStyle(Color.pitchMuted) }
            VStack(spacing: 10) {
                Image(systemName: "headphones").font(.title2)
                    .foregroundStyle(Color.pitch).accessibilityHidden(true)
                ZStack {
                    // The longest neutral status reserves space without
                    // exposing any answer or correct/incorrect detail.
                    listeningText("Choose your answer.").hidden().accessibilityHidden(true)
                    listeningText("Playing…").hidden().accessibilityHidden(true)
                    Text("Answer submitted.").hidden().accessibilityHidden(true)
                    if phase == .next {
                        Text("Answer submitted.")
                    } else {
                        listeningText(phase == .playing ? "Playing…" : "Choose your answer.")
                    }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.pitchMuted)
                question.font(.title2.bold()).accessibilityAddTraits(.isHeader)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(18)
            .pitchPanel()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
        .accessibilityFocused($focused)
        .onChange(of: phase, initial: true) {
            // Practice feedback takes focus itself. In assessment, no
            // feedback exists, so the neutral submission status owns it.
            if phase != .next || focusOnSubmit { focused = true }
        }
    }
}

/// The immediately answered practice explanation takes its own accessible
/// focus, while the options above stay present and disabled. No assessment
/// branch instantiates this view before completing.
struct ListeningFeedbackPanel<Content: View>: View {
    let identifier: String
    @ViewBuilder let content: () -> Content
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).pitchPanel()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
            .accessibilityFocused($focused)
            .onAppear { focused = true }
    }
}

@MainActor
struct ListeningControls<Run: ListeningRun> {
    typealias Action = ListeningSession<Run>.Action
    let session: ListeningSession<Run>
    let stacked: Bool
    let send: (Action) -> Void

    var layout: AnyLayout {
        stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
    }

    func button(_ text: Text, _ id: String, _ action: Action, secondary: Bool = false) -> some View {
        Button { send(action) } label: {
            text.font(.headline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(PitchActionStyle(role: secondary ? .secondary : .primary, solid: true))
        .accessibilityIdentifier("listen-" + id)
    }

    func option(_ text: Text, _ id: String, _ selected: Bool, edit: @escaping () -> Void) -> some View {
        Button { send(.configure(edit)) } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                text.font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .padding(.horizontal, 10)
            .pitchPanel(corner: 12, selected: selected)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("listen-" + id)
    }

    /// On normal sizes this is pinned by ListeningPage; on accessibility
    /// and compact-height layouts it sits in the same scroll hierarchy.
    func focusActions(_ run: Run, labels: ListeningFocusActions<Run>, stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { send(.stop) } label: {
                labels.stop.font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.pitchNegative)
            .accessibilityIdentifier("listen-stop")
            if run.phase == .next {
                button(labels.next, "next", .more)
            } else if let replay = labels.replay(run) {
                button(replay, "replay", .more, secondary: true)
                    .disabled(!run.canReplay)
            } else if !stacked {
                // Do not let a flexible clear view expand the safe-area
                // footer. No inaccessible fake Replay control is created.
                Color.clear.frame(height: 50).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
            }
        }
    }

    func start(_ make: @escaping () throws -> Run) -> some View {
        button(Text("\(listeningText("Start and play")) · \(session.percent ?? 0)%"), "start", .start(make))
            .disabled(session.preview != nil || session.percent == nil)
    }
}

struct ListeningPage<Run: ListeningRun, Content: View>: View {
    let title: Text
    let actions: ListeningFocusActions<Run>
    @ViewBuilder let content: (ListeningControls<Run>) -> Content
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(PracticeFocus.self) private var focus: PracticeFocus?
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("volume") private var volume = 0.35
    @State private var session = ListeningSession<Run>()
    @State private var visible = false
    @State private var focusID = UUID()

    private var activeRun: Bool { session.run != nil && session.run?.phase != .done }
    private var pinsControls: Bool { activeRun && height != .compact && !type.isAccessibilitySize }

    private func updateFocus() {
        if visible && activeRun { focus?.acquire(focusID) }
        else { focus?.release(focusID) }
    }

    private func refresh() {
        session.update(player: player, active: visible && scene == .active, volume: volume)
    }

    var body: some View {
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let ticket = session.revision
        let controls = ListeningControls(session: session, stacked: type.isAccessibilitySize || type >= .xxLarge) {
            guard visible, scene == .active else { return }
            refresh()
            session.send($0, from: ticket)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if top && !activeRun { title.font(.title.bold()).accessibilityAddTraits(.isHeader) }
                if session.failed || (scene == .active && visible && session.percent == nil) {
                    listeningText("Check your audio output and reference volume, then try again.")
                        .foregroundStyle(Color.pitchNegative)
                }
                if session.stopped {
                    Group {
                        if let remaining = session.missing {
                            Text("\(listeningText("Stopped without a score. Unanswered")) · \(remaining)")
                        } else {
                            listeningText("Practice stopped. No result was generated.")
                        }
                    }
                    .font(.headline)
                    .accessibilityIdentifier("listen-stopped")
                }
                content(controls)
                if activeRun, let run = session.run, !pinsControls {
                    controls.focusActions(run, labels: actions, stacked: true)
                }
                if activeRun {
                    listeningText("Output is uncalibrated. Start low and rest if uncomfortable.")
                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                }
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .id(session.run?.phase == .done ? 2 : session.run == nil ? 0 : 1)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsControls, let run = session.run {
                VStack(spacing: 0) {
                    Divider().overlay(Color.pitchRule)
                    controls.focusActions(run, labels: actions, stacked: type >= .xxLarge)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                        .frame(maxWidth: 620)
                        .frame(maxWidth: .infinity)
                }
                .background(Color.pitchSurface)
            }
        }
        .pitchPage()
        .navigationTitle(top && !activeRun ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(activeRun)
        .onAppear { visible = true; refresh(); updateFocus() }
        .onChange(of: activeRun) { updateFocus() }
        .onChange(of: scene) { refresh() }
        .onChange(of: volume) { refresh() }
        .onChange(of: ObjectIdentifier(player)) { refresh() }
        .onDisappear {
            visible = false
            focus?.release(focusID)
            session.leave()
        }
    }
}
