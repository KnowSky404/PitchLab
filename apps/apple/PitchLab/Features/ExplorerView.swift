import PitchLabCore
import SwiftUI

struct ExplorerView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("volume") private var volume = 0.35
    @Environment(TonePlayer.self) private var player
    @State private var octave = 4
    @State private var pitchClass = 9

    // The octave picker and chromatic grid constrain MIDI to 48...83.
    private func note(_ index: Int) -> Note {
        try! Note(midi: (octave + 1) * 12 + index)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                readout(note(pitchClass))
                if player.failed {
                    Label("Playback failed. Check your audio output and try again.", systemImage: "exclamationmark.triangle")
                        .accessibilityIdentifier("playback-error")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Octave").font(.headline)
                    Picker("Octave", selection: $octave) {
                        ForEach(3...5, id: \.self) { value in
                            Text(verbatim: "C\(value) – B\(value)").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("octave")
                    .onChange(of: octave) { player.stop() }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tap a note to listen").font(.headline)
                    let count = type.isAccessibilitySize ? 2 : (size == .regular ? 6 : 4)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), spacing: 10) {
                        ForEach(0..<12, id: \.self) { index in
                            key(note(index))
                        }
                    }
                }
                Label("Each step is one semitone. Move up one octave to double the frequency.", systemImage: "lightbulb")
                    .font(.subheadline)
                    .foregroundStyle(Color.primary.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: 740)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Tone Explorer")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { player.stop() }
        .onChange(of: phase) { if phase != .active { player.stop() } }
        .onChange(of: volume) { player.stop() }
    }

    private func readout(_ note: Note) -> some View {
        VStack(spacing: 8) {
            Text(note.name)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityIdentifier("selected-note")
            Text(verbatim: note.frequency.formatted(.number.precision(.fractionLength(2))) + " Hz")
                .font(.title2.monospacedDigit())
                .foregroundStyle(Color.pitch)
                .accessibilityIdentifier("frequency")
            Text(verbatim: "MIDI \(note.midi)  ·  A4 = 440 Hz")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.primary.opacity(0.7))
            if size == .regular {
                SinePreview(frequency: note.frequency)
            }
            Button {
                if player.isPlaying {
                    player.stop()
                } else {
                    player.play(frequency: note.frequency, volume: volume)
                }
            } label: {
                Label(player.isPlaying ? "Stop playback" : "Play note",
                      systemImage: player.isPlaying ? "stop.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Color(uiColor: .systemBackground))
            .accessibilityIdentifier(player.isPlaying ? "stop" : "play")
            .padding(.top, 8)
        }
        .padding(20)
        .background(Color.pitch.opacity(0.08), in: .rect(cornerRadius: 24))
    }

    private func key(_ note: Note) -> some View {
        let selected = note.pitchClass == pitchClass
        return Button {
            pitchClass = note.pitchClass
            player.play(frequency: note.frequency, volume: volume)
        } label: {
            VStack(spacing: 4) {
                Text(note.name).font(.headline)
                Text(note.solfege).font(.caption)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(selected ? Color.pitch.opacity(0.14) : Color(uiColor: .secondarySystemBackground),
                        in: .rect(cornerRadius: 14))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 14).strokeBorder(Color.pitch, lineWidth: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(note.name), \(note.solfege)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("note-\(note.midi)")
    }
}


/// A mathematical preview at a fixed time scale, independent of device volume.
private struct SinePreview: View {
    let frequency: Double

    var body: some View {
        VStack(spacing: 4) {
            Canvas { context, size in
                let center = size.height / 2
                var axis = Path()
                axis.move(to: CGPoint(x: 0, y: center))
                axis.addLine(to: CGPoint(x: size.width, y: center))
                context.stroke(axis, with: .color(.secondary.opacity(0.4)))
                var wave = Path()
                wave.move(to: CGPoint(x: 0, y: center))
                for sample in 1...512 {
                    let x = Double(sample) / 512
                    let y = center - sin(x * 0.008 * frequency * 2 * .pi) * center * 0.85
                    wave.addLine(to: CGPoint(x: x * size.width, y: y))
                }
                context.stroke(wave, with: .color(.pitch), lineWidth: 2.5)
            }
            .frame(height: 112)
            Text("Sine wave over 8 milliseconds")
                .font(.caption).foregroundStyle(Color.primary.opacity(0.7))
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
