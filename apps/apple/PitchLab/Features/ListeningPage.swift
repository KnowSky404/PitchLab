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
        .buttonStyle(PitchActionStyle(role: secondary ? .secondary : .primary))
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

    func start(_ make: @escaping () throws -> Run) -> some View {
        button(Text("\(listeningText("Start and play")) · \(session.percent ?? 0)%"), "start", .start(make))
            .disabled(session.preview != nil || session.percent == nil)
    }
}

struct ListeningPage<Run: ListeningRun, Content: View>: View {
    let title: Text
    @ViewBuilder let content: (ListeningControls<Run>) -> Content
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var scene
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    @AppStorage("volume") private var volume = 0.35
    @State private var session = ListeningSession<Run>()
    @State private var visible = false

    private func refresh() {
        session.update(player: player, active: visible && scene == .active, volume: volume)
    }

    var body: some View {
        let top = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let ticket = session.revision
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if top { title.font(.title.bold()).accessibilityAddTraits(.isHeader) }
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
                content(ListeningControls(session: session, stacked: type.isAccessibilitySize || type >= .xxLarge) {
                    guard visible, scene == .active else { return }
                    refresh()
                    session.send($0, from: ticket)
                })
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .id(session.run?.phase == .done ? 2 : session.run == nil ? 0 : 1)
        .pitchPage()
        .navigationTitle(top ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true; refresh() }
        .onChange(of: scene) { refresh() }
        .onChange(of: volume) { refresh() }
        .onChange(of: ObjectIdentifier(player)) { refresh() }
        .onDisappear { visible = false; session.leave() }
    }
}
