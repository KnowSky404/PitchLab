import PitchLabCore
import SwiftUI

struct ExplorerView: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.colorScheme) private var appearance
    @ScaledMetric(relativeTo: .subheadline) private var keyScale: CGFloat = 1
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("solfege") private var showSolfege = true
    @AppStorage("volume") private var volume = 0.35
    @Environment(TonePlayer.self) private var player
    @State private var visible = false
    @State private var octave = 4
    @State private var pitchClass: Int

    enum Start { case free, dailyOctave }

    init(start: Start = .free) {
        // Middle C for free exploration. The Home lesson explicitly starts on A4.
        _pitchClass = State(initialValue: start == .dailyOctave ? 9 : 0)
    }

    private var supportsShortcuts: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private var usesTopTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && size == .regular }

    // The octave picker and note controls constrain MIDI to 36...95 (C2–B6).
    private func note(_ index: Int) -> Note {
        try! Note(midi: (octave + 1) * 12 + index)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if usesTopTabs {
                    Text("Tone Explorer")
                        .font(.title.bold())
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("explorer-heading")
                }
                readout(note(pitchClass))
                if player.failed {
                    Label("Playback failed. Check your audio output and try again.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.pitchNegative)
                        .accessibilityIdentifier("playback-error")
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Octave").font(.headline)
                    let layout = type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                        : AnyLayout(HStackLayout(spacing: 12))
                    layout {
                        Picker("Octave", selection: $octave) {
                            ForEach(2...6, id: \.self) { value in
                                Text(verbatim: "C\(value) – B\(value)").tag(value)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("octave")
                        .onChange(of: octave) { player.stop() }
                        HStack(spacing: 12) {
                            octaveButton(up: false)
                            octaveButton(up: true)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    Text("Tap a note to listen").font(.headline)
                    if supportsShortcuts {
                        ExplorerKeyboardControl(isActive: visible && phase == .active) { index in
                            selectAndPlay(note(index))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if type.isAccessibilitySize {
                        noteGrid
                    } else {
                        ViewThatFits(in: .horizontal) {
                            piano
                            noteGrid
                        }
                    }
                }
                Label("Each step is one semitone. Move up one octave to double the frequency.", systemImage: "lightbulb")
                    .font(.subheadline)
                    .foregroundStyle(Color.pitchMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ComparisonLink()
            }
            .frame(maxWidth: 740)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .pitchPage()
        .navigationTitle(usesTopTabs ? Text(verbatim: "") : Text("Tone Explorer"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { visible = true }
        .onDisappear {
            visible = false
            player.stop()
        }
        .onChange(of: phase) { if phase != .active { player.stop() } }
        .onChange(of: volume) { player.stop() }
    }

    private func octaveButton(up: Bool) -> some View {
        Button {
            octave = min(6, max(2, octave + (up ? 1 : -1)))
        } label: {
            Image(systemName: up ? "plus" : "minus")
                .font(.headline)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .disabled(octave == (up ? 6 : 2))
        .accessibilityLabel(up ? Text("Raise one octave", tableName: "Explorer")
                               : Text("Lower one octave", tableName: "Explorer"))
        .accessibilityValue(Text(verbatim: "C\(octave) – B\(octave)"))
        .accessibilityIdentifier(up ? "octave-up" : "octave-down")
    }

    private func selectAndPlay(_ note: Note) {
        pitchClass = note.pitchClass
        player.play(frequency: note.frequency, volume: volume)
    }

    private func readout(_ note: Note) -> some View {
        VStack(spacing: 8) {
            Text(note.name)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityIdentifier("selected-note")
            if showSolfege {
                Text(note.solfege)
                    .font(.subheadline)
                    .foregroundStyle(Color.pitchMuted)
                    .accessibilityIdentifier("selected-solfege")
            }
            Text(verbatim: note.frequency.formatted(.number.precision(.fractionLength(2))) + " Hz")
                .font(.title2.monospacedDigit())
                .foregroundStyle(Color.pitch)
                .accessibilityIdentifier("frequency")
            Text(verbatim: "MIDI \(note.midi)  ·  A4 = 440 Hz")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(Color.pitchMuted)
            if size == .regular {
                SinePreview(frequency: note.frequency)
            }
            Group {
                if player.isPlaying {
                    playbackButton(note).buttonStyle(PitchPlaybackStopStyle())
                } else {
                    playbackButton(note).buttonStyle(PitchActionStyle(solid: true))
                }
            }
            .accessibilityIdentifier(player.isPlaying ? "stop" : "play")
            .padding(.top, 8)
        }
        .padding(20)
        .pitchPanel()
    }

    private func playbackButton(_ note: Note) -> some View {
        Button {
            if player.isPlaying {
                player.stop()
            } else {
                player.play(frequency: note.frequency, volume: volume)
            }
        } label: {
            Label(player.isPlaying ? "Stop playback" : "Play note",
                  systemImage: player.isPlaying ? "stop.fill" : "play.fill")
                .font(.headline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
    }

    private var noteGrid: some View {
        let count = type.isAccessibilitySize ? 2 : (size == .regular ? 6 : 4)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: count), spacing: 10) {
            ForEach(0..<12, id: \.self) { index in
                key(note(index))
            }
        }
    }

    private var piano: some View {
        GeometryReader { geometry in
            ForEach(ExplorerPiano.keys(in: geometry.size, scale: keyScale)) { placement in
                key(note(placement.id), piano: placement)
                    .frame(width: placement.frame.width, height: placement.frame.height)
                    .position(x: placement.frame.midX, y: placement.frame.midY)
                    .zIndex(placement.sharp ? 1 : 0)
                    .accessibilitySortPriority(Double(12 - placement.id))
            }
        }
        .frame(minWidth: ExplorerPiano.minimumWidth(scale: keyScale), maxWidth: .infinity)
        .frame(height: 228 * max(1, keyScale))
        .accessibilityElement(children: .contain)
    }

    private func key(_ note: Note, piano: ExplorerPiano.Key? = nil) -> some View {
        let selected = note.pitchClass == pitchClass
        let shortcut = supportsShortcuts ? ExplorerShortcuts.key(for: note) : nil
        let title = VStack(spacing: 4) {
            Text(note.name).font(piano == nil ? .headline : .subheadline.bold())
            if showSolfege { Text(note.solfege).font(.caption) }
            if let shortcut {
                HStack(spacing: 4) {
                    Image(systemName: "keyboard")
                    Text(verbatim: shortcut).bold()
                }
                .font(.caption)
            }
        }
        return Button {
            selectAndPlay(note)
        } label: {
            if let piano {
                let light = appearance == .dark ? Color.pitchInk : Color.pitchSurface
                let dark = appearance == .dark ? Color.pitchSurface : Color.pitchInk
                let fill = selected ? Color.pitchActionStart : (piano.sharp ? dark : light)
                let ink = selected ? Color.pitchActionInk : (piano.sharp ? light : dark)
                let shape = UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8)
                VStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .opacity(selected ? 1 : 0)
                    title
                }
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .foregroundStyle(ink)
                .background(fill, in: shape)
                .overlay {
                    shape.strokeBorder(piano.sharp ? dark : Color.pitchRule, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .contentShape(piano.hitArea)
            } else {
                title
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 62)
                    .pitchPanel(corner: 14, selected: selected)
                    .contentShape(.rect)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: showSolfege ? "\(note.name), \(note.solfege)" : note.name))
        .accessibilityValue(shortcut.map { Text("Keyboard shortcut \($0)") } ?? Text(verbatim: ""))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("note-\(note.midi)")
    }
}

/// Owns only the visible control's first responder. This is not a window handler,
/// UIKeyCommand registry, or text field: it cannot intercept typing elsewhere.
private struct ExplorerKeyboardControl: UIViewRepresentable {
    @Environment(\.locale) private var locale
    let isActive: Bool
    let play: (Int) -> Void

    func makeUIView(context: Context) -> KeyboardButton {
        let button = KeyboardButton(type: .system)
        button.accessibilityIdentifier = "explorer-note-shortcuts"
        button.addTarget(button, action: #selector(KeyboardButton.requestFocus), for: .touchUpInside)
        button.refresh()
        return button
    }

    func updateUIView(_ button: KeyboardButton, context: Context) {
        // UIKit otherwise selects strings using the system language, independently of SwiftUI.
        let strings = Bundle.main.url(forResource: locale.identifier, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? .main
        button.title = String(localized: "Focus note shortcuts", bundle: strings)
        button.focusedStatus = String(localized: "Note shortcuts focused", bundle: strings)
        button.idleStatus = String(localized: "Select this control to play notes with the keyboard.", bundle: strings)
        button.play = play
        button.active = isActive
        if !isActive { button.leave() }
        button.refresh()
    }

    static func dismantleUIView(_ button: KeyboardButton, coordinator: ()) {
        button.leave()
        button.play = nil
    }

    final class KeyboardButton: UIButton {
        var active = false
        var title = ""
        var focusedStatus = ""
        var idleStatus = ""
        private var heldKeys: Set<UIKeyboardHIDUsage> = []
        var play: ((Int) -> Void)?

        override var canBecomeFirstResponder: Bool { active && window != nil }

        @objc func requestFocus() {
            guard active else { return }
            _ = becomeFirstResponder()
            refresh()
        }

        override func resignFirstResponder() -> Bool {
            heldKeys.removeAll()
            let result = super.resignFirstResponder()
            refresh()
            return result
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            if newWindow == nil { leave() }
            super.willMove(toWindow: newWindow)
        }

        func leave() {
            if isFirstResponder { _ = resignFirstResponder() }
        }

        func refresh() {
            let status = isFirstResponder ? focusedStatus : idleStatus
            var style = UIButton.Configuration.tinted()
            style.title = title
            style.subtitle = status
            style.image = UIImage(systemName: "keyboard")
            style.imagePadding = 8
            style.titleAlignment = .leading
            style.subtitleLineBreakMode = .byWordWrapping
            configuration = style
            accessibilityLabel = title
            accessibilityValue = status
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            if active, isFirstResponder, canBecomeFirstResponder, presses.count == 1,
               let key = presses.first?.key,
               key.modifierFlags.intersection([.command, .control, .alternate]).isEmpty,
               let note = ExplorerShortcuts.pitchClass(for: key.characters) {
                if heldKeys.insert(key.keyCode).inserted { play?(note) }
            } else {
                super.pressesBegan(presses, with: event)
            }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unhandled = removeHeldKeys(presses)
            if !unhandled.isEmpty { super.pressesEnded(unhandled, with: event) }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let unhandled = removeHeldKeys(presses)
            if !unhandled.isEmpty { super.pressesCancelled(unhandled, with: event) }
        }

        private func removeHeldKeys(_ presses: Set<UIPress>) -> Set<UIPress> {
            Set(presses.filter { press in
                guard let code = press.key?.keyCode else { return true }
                return heldKeys.remove(code) == nil
            })
        }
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
                context.stroke(axis, with: .color(.pitchRule))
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
                .font(.caption).foregroundStyle(Color.pitchMuted)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }
}
