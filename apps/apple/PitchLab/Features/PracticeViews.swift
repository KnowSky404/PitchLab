import SwiftUI

struct HomeView: View {
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                #if DEBUG
                if let session = SilentDirectionPlayback.session {
                    Text(verbatim: "UI TEST · SILENT")
                        .accessibilityIdentifier("silent-direction-" + session)
                }
                #endif
                Text("Build your ear by listening to one note at a time.")
                    .font(.title3)
                    .foregroundStyle(Color.pitchMuted)
                VStack(alignment: .leading, spacing: 16) {
                    Label("Today’s practice", systemImage: "headphones")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.pitch)
                    OctaveWaves()
                        .frame(height: size == .regular ? 168 : 114)
                    Text("Hear an octave")
                        .font(.title.bold())
                    Text("Play A4, then try A5. Listen for what changes when the frequency doubles.")
                        .foregroundStyle(Color.pitchHeroMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    NavigationLink {
                        ExplorerView(start: .dailyOctave)
                    } label: {
                        Label("Open Tone Explorer", systemImage: "pianokeys")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(PitchActionStyle())
                    .accessibilityIdentifier("daily")
                }
                .padding(22)
                .pitchHero()
                NavigationLink {
                    DirectionView()
                } label: {
                    Label("Practice Pitch Direction", systemImage: "arrow.up.arrow.down")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(PitchActionStyle(role: .secondary))
                .accessibilityIdentifier("home-direction")
                ComparisonLink()
                    .buttonStyle(PitchActionStyle(role: .secondary))
                PracticeGoalView()
                RecentActivityView()
                ListeningLinks()
                    .buttonStyle(PitchActionStyle(role: .secondary))
                let layout = size == .regular && !type.isAccessibilitySize
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 32))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                layout {
                    tip("Start quietly", "Lower your device volume before listening.", "speaker.wave.1")
                    tip("Explore freely", "Tone Explorer is unscored. Find completed rounds in History.", "music.note")
                }
            }
            .frame(maxWidth: 720)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .pitchPage()
        .navigationTitle(size == .regular ? "Home" : "PitchLab")
    }

    private func tip(_ title: LocalizedStringKey, _ body: LocalizedStringKey, _ icon: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .foregroundStyle(Color.pitch)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(body).foregroundStyle(Color.pitchMuted).font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Two illustrative cycles and four over the same interval, never a captured signal.
private struct OctaveWaves: View {
    var body: some View {
        HStack(spacing: 16) {
            VStack {
                Text("A4")
                Spacer()
                Text("A5")
            }
            .font(.subheadline.bold().monospaced())
            .padding(.vertical, 10)
            Canvas { context, size in
                for row in 0...1 {
                    var path = Path()
                    let center = size.height * (row == 0 ? 0.25 : 0.75)
                    for step in 0...240 {
                        let x = Double(step) / 240
                        let y = center - sin(x * .pi * (row == 0 ? 4 : 8)) * size.height * 0.17
                        let point = CGPoint(x: x * size.width, y: y)
                        if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                    context.stroke(path, with: .color(row == 0 ? .pitch : .indigo),
                                   style: StrokeStyle(lineWidth: 3, lineCap: .round))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

struct TrainingView: View {
    var body: some View {
        List {
            Section("Available") {
                NavigationLink {
                    DirectionView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Pitch Direction").font(.headline)
                            Text("Listen to two tones and compare their pitch.")
                                .font(.subheadline).foregroundStyle(Color.pitchMuted)
                        }
                        .padding(.vertical, 6)
                    } icon: {
                        Image(systemName: "arrow.up.arrow.down")
                    }
                }
                .accessibilityIdentifier("direction")
                NavigationLink {
                    ExplorerView()
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tone Explorer").font(.headline)
                            Text("Choose a note and hear its pitch.")
                                .font(.subheadline).foregroundStyle(Color.pitchMuted)
                        }
                        .padding(.vertical, 6)
                    } icon: {
                        Image(systemName: "pianokeys")
                    }
                }
                .accessibilityIdentifier("explorer")
                ComparisonLink()
                NavigationLink {
                    MonitorView()
                } label: {
                    Label("Pitch Monitor", systemImage: "waveform")
                }
                .accessibilityIdentifier("monitor")
                NavigationLink {
                    VocalView(matching: false)
                } label: {
                    Label("Pitch Control", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("vocal-control")
                NavigationLink {
                    VocalView(matching: true)
                } label: {
                    Label("Vocal Pitch Matching", systemImage: "mic")
                }
                .accessibilityIdentifier("vocal-matching")
                ListeningLinks()
            }
            .pitchRow()
        }
        .pitchListPage()
        .navigationTitle("Training")
    }
}
