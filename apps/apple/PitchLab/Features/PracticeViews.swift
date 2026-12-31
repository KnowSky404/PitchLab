import SwiftUI

struct HomeView: View {
    let openHistory: () -> Void
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                #if DEBUG
                if let session = SilentDirectionPlayback.session {
                    Text(verbatim: "UI TEST · SILENT")
                        .accessibilityIdentifier("silent-direction-" + session)
                }
                #endif
                if size == .regular {
                    Text("Today").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                if !type.isAccessibilitySize {
                    Text("PitchLab · Daily listening practice")
                        .font(.subheadline)
                        .foregroundStyle(Color.pitchMuted)
                }
                if size == .regular && !type.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 18) {
                            recommendation
                            daily
                            goal
                        }
                        .frame(maxWidth: .infinity)
                        RecentActivityView(openHistory: openHistory)
                            .frame(maxWidth: .infinity)
                    }
                } else {
                    recommendation
                    daily
                    RecentActivityView(openHistory: openHistory)
                    goal
                }
            }
            .frame(maxWidth: size == .regular && !type.isAccessibilitySize ? 1000 : 520, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .pitchPage()
        .navigationTitle(size == .regular ? Text(verbatim: "") : Text("Today"))
    }

    private var recommendation: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "headphones").font(.system(size: 19, weight: .semibold)).accessibilityHidden(true)
                Text("Try first · 10 questions").font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(Color.pitch)
            Text("Pitch Direction")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("Is the second tone higher or lower?")
                .font(.body)
                .foregroundStyle(Color.pitchInk)
            Text("Start with low device volume. Get feedback after each practice pair.")
                .font(.subheadline)
                .foregroundStyle(Color.pitchMuted)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                DirectionView()
            } label: {
                Label("Practice Pitch Direction", systemImage: "play.fill")
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 12)
                    .foregroundStyle(Color.pitchOnPrimary)
                    .background(Color.pitch, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home-direction")
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.pitchSelection, in: RoundedRectangle(cornerRadius: 20))
        .overlay {
            RoundedRectangle(cornerRadius: 20).strokeBorder(Color.pitchRule, lineWidth: 1).allowsHitTesting(false)
        }
    }

    private var goal: some View {
        PracticeGoalView()
            .padding(16)
            .pitchPanel()
    }

    // Preserve the A4/A5 shortcut as a low-emphasis link, rather than a
    // competing call to action or a second copy of the training directory.
    private var daily: some View {
        NavigationLink {
            ExplorerView(start: .dailyOctave)
        } label: {
            HStack {
                Label("Open Tone Explorer", systemImage: "pianokeys")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
            }
            .foregroundStyle(Color.pitch)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("daily")
    }
}

/// A single consistent module-row treatment. Keep the existing destination
/// and accessibility identifier at each link; this view owns only presentation.
struct TrainingRow: View {
    let title: Text
    let hint: Text
    let symbol: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Color.pitch)
                .frame(width: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                title.font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.pitchInk)
                    .fixedSize(horizontal: false, vertical: true)
                hint.font(.caption)
                    .foregroundStyle(Color.pitchMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.pitchMuted)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

struct TrainingView: View {
    @Environment(\.horizontalSizeClass) private var size
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if size == .regular {
                    Text("Training").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                if !type.isAccessibilitySize {
                    Text("Choose a skill to practice")
                        .font(.subheadline)
                        .foregroundStyle(Color.pitchMuted)
                }
                if size == .regular && !type.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 20) {
                        hearing.frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 18) {
                            vocal
                            rhythm
                            tools
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    hearing
                    vocal
                    rhythm
                    tools
                }
            }
            .frame(maxWidth: size == .regular && !type.isAccessibilitySize ? 1000 : 520, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .pitchPage()
        .navigationTitle(size == .regular ? Text(verbatim: "") : Text("Training"))
    }

    private var hearing: some View {
        group("Listen", id: "training-listen") {
            NavigationLink {
                DirectionView()
            } label: {
                TrainingRow(title: Text("Pitch Direction"),
                            hint: Text("Listen to two tones and compare their pitch."), symbol: "arrow.up.arrow.down")
            }
            .accessibilityIdentifier("direction")
            divider
            PitchPracticeLinks()
            divider
            ComparisonLink(directory: true)
        }
    }

    private var vocal: some View {
        group("Hum along", id: "training-hum") {
            NavigationLink {
                VocalView(matching: false)
            } label: {
                TrainingRow(title: Text("Pitch Control"),
                            hint: Text("Steady pitch and glides · microphone"), symbol: "waveform.path")
            }
            .accessibilityIdentifier("vocal-control")
            divider
            NavigationLink {
                VocalView(matching: true)
            } label: {
                TrainingRow(title: Text("Vocal Pitch Matching"),
                            hint: Text("Match a target note · microphone"), symbol: "mic")
            }
            .accessibilityIdentifier("vocal-matching")
        }
    }

    private var rhythm: some View {
        group("Feel the beat", id: "training-rhythm") {
            RhythmPracticeLinks()
        }
    }

    private var tools: some View {
        group("Free tools", id: "training-tools") {
            NavigationLink {
                ExplorerView()
            } label: {
                TrainingRow(title: Text("Tone Explorer"),
                            hint: Text("Choose a note and hear its pitch."), symbol: "pianokeys")
            }
            .accessibilityIdentifier("explorer")
            divider
            NavigationLink {
                MonitorView()
            } label: {
                TrainingRow(title: Text("Pitch Monitor"),
                            hint: Text("Live pitch · microphone · unscored"), symbol: "waveform")
            }
            .accessibilityIdentifier("monitor")
        }
    }

    private func group<Content: View>(_ title: LocalizedStringKey, id: String,
                                       @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            VStack(spacing: 0) { content() }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .pitchPanel(corner: 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var divider: some View {
        Divider().overlay(Color.pitchRule)
    }
}
