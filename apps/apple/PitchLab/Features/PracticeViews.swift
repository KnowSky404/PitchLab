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
                VStack(alignment: .leading, spacing: 12) {
                    Label("Try first · 10 questions", systemImage: "headphones")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color.pitch)
                    Text("Is the second tone higher or lower?")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Lower the volume first. Choose Practice for feedback after each pair.")
                        .foregroundStyle(Color.pitchHeroMuted)
                    NavigationLink {
                        DirectionView()
                    } label: {
                        Label("Practice Pitch Direction", systemImage: "arrow.up.arrow.down")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(PitchActionStyle())
                    .accessibilityIdentifier("home-direction")
                }
                .padding(20)
                .pitchHero()

                VStack(alignment: .leading, spacing: 8) {
                    Text("Play A4, then try A5. Listen for what changes when the frequency doubles.")
                        .foregroundStyle(Color.pitchMuted)
                    NavigationLink {
                        ExplorerView(start: .dailyOctave)
                    } label: {
                        Label("Open Tone Explorer", systemImage: "pianokeys")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(PitchActionStyle(role: .secondary))
                    .accessibilityIdentifier("daily")
                }
                PracticeGoalView()
                RecentActivityView()
                let layout = size == .regular && !type.isAccessibilitySize
                    ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                    : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
                layout {
                    path("Listen", "Compare pitch distances or identify notes using a reference.",
                         "ear", "home-listen") {
                        ComparisonLink()
                        PitchPracticeLinks()
                    }
                    VStack(alignment: .leading, spacing: 24) {
                        path("Hum along", "Check a comfortable hum, glide or match a tone. Start the mic only when ready.",
                             "mic", "home-hum") {
                            VocalPracticeLinks()
                        }
                        path("Feel the beat", "Listen for even beats, then compare two rhythms.",
                             "metronome", "home-rhythm") {
                            RhythmPracticeLinks()
                        }
                    }
                }
            }
            .frame(maxWidth: 720)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .pitchPage()
        .navigationTitle(size == .regular ? "Home" : "PitchLab")
    }

    private func path<Links: View>(_ title: LocalizedStringKey, _ hint: LocalizedStringKey,
                                   _ icon: String, _ id: String, @ViewBuilder links: () -> Links) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            Text(hint)
                .font(.subheadline)
                .foregroundStyle(Color.pitchMuted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier(id + "-hint")
            links()
                .buttonStyle(HomeLinkStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .pitchPanel()
    }
}

private struct HomeLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption.bold())
                .accessibilityHidden(true)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(Color.pitch)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
        .background(configuration.isPressed ? Color.pitchSelection : Color.clear, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct VocalPracticeLinks: View {
    var body: some View {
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
                VocalPracticeLinks()
                PitchPracticeLinks()
                RhythmPracticeLinks()
            }
            .pitchRow()
        }
        .pitchListPage()
        .navigationTitle("Training")
    }
}
