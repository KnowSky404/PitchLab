import PitchLabCore
import SwiftUI

struct MonitorView: View {
    @Environment(TonePlayer.self) private var player
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var scene
    @State private var capture = MonitorSource()
    @State private var visible = false
    private static let notes = (36...82).compactMap { try? Note(midi: $0) }
    @State private var target = ""
    @State private var invalidTarget = false
    @State private var tolerance = 100
    @AppStorage("monitorAnchorHz") private var anchor = 0.0
    @FocusState private var editing: Bool

    // Regular iPad windows reserve the center of the bar for the top tabs.
    private var usesTopTabs: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && width == .regular
    }

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 680)
                .padding()
                .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            if isStartingOrActive {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) { capture.stop() } label: {
                        if usesTopTabs {
                            Label("Stop microphone", systemImage: "stop.circle.fill")
                                .labelStyle(.titleAndIcon)
                        } else {
                            Label("Stop microphone", systemImage: "stop.circle.fill")
                                .labelStyle(.iconOnly)
                        }
                    }
                    .tint(Color.pitchNegative)
                    .accessibilityIdentifier("monitor-stop")
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { editing = false }
            }
        }
        .pitchPage()
        .onChange(of: target, initial: true) {
            let text = target.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                invalidTarget = false
                capture.setTarget(nil)
            } else if let hz = Double(text.replacingOccurrences(of: ",", with: ".")) {
                invalidTarget = !capture.setTarget(hz)
                if invalidTarget { capture.setTarget(nil) }
            } else {
                // Invalid text must not leave a stale target active.
                invalidTarget = true
                capture.setTarget(nil)
            }
        }
        .navigationTitle(usesTopTabs ? Text(verbatim: "") : Text("Pitch Monitor"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            visible = true
            capture.setForeground(scene == .active)
        }
        .onDisappear {
            visible = false
            capture.setForeground(false)
        }
        .onChange(of: scene) { capture.setForeground(visible && scene == .active) }
    }

    private var isStartingOrActive: Bool {
        capture.monitor.phase == .monitoring || capture.monitor.phase == .awaitingPermission
            || capture.monitor.phase == .ready
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            if usesTopTabs {
                Text("Pitch Monitor")
                    .font(.title.bold())
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("monitor-heading")
            }
            VStack(alignment: .leading, spacing: 10) {
                if !isStartingOrActive {
                    Text("Tap Start to use your microphone for live pitch on this device. Audio is never saved or sent.")
                        .foregroundStyle(Color.pitchMuted)
                }
                if MonitorSource.usesSyntheticFixture {
                    Text("Simulation • Microphone not used")
                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                        .accessibilityIdentifier("monitor-synthetic")
                }
                if capture.permissionPaused {
                    Text("Permission paused setup. Tap Start again to continue.")
                        .foregroundStyle(Color.pitchMuted)
                }
                Text(status).font(.headline)
                    .foregroundStyle(capture.monitor.phase == .denied || capture.monitor.phase == .interrupted
                                     ? Color.pitchNegative : Color.pitchInk)
                    .accessibilityIdentifier("monitor-status")
                if isStartingOrActive {
                    Text("Use Stop to end microphone monitoring.")
                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                }
                if capture.audioRestorationFailed {
                    Text("Microphone stopped, but the audio session could not be fully restored.")
                        .foregroundStyle(Color.pitchMuted)
                        .accessibilityIdentifier("monitor-audio-restoration")
                }
                if !isStartingOrActive {
                    Button { capture.start(player: player) } label: {
                        Label("Start microphone", systemImage: "mic.fill")
                            .font(.headline).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(PitchActionStyle(solid: true))
                    .disabled(!visible || scene != .active || invalidTarget)
                    .accessibilityIdentifier("monitor-start")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .pitchPanel()

            if capture.monitor.phase == .monitoring {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Live pitch").font(.headline).accessibilityAddTraits(.isHeader)
                    if let reading = capture.monitor.current {
                        PitchMetricRow(title: "Estimated pitch",
                                       value: Text("\(reading.frequencyHz, format: .number.precision(.fractionLength(1))) Hz"))
                        PitchMetricRow(title: "Nearest note", value: Text(verbatim: reading.note.name))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(Text("Nearest note"))
                            .accessibilityValue(Text(verbatim: reading.note.name))
                            .accessibilityIdentifier("monitor-nearest-note")
                        PitchMetricRow(title: "Pitch confidence",
                                       value: Text(reading.confidence, format: .percent.precision(.fractionLength(0))))
                        PitchMetricRow(title: "Nearest-note error",
                                       value: Text("\(reading.nearestErrorCents, format: .number.precision(.fractionLength(1))) cents"))
                        guidance
                        if let error = reading.targetErrorCents {
                            PitchMetricRow(title: "Target error", value: Text("\(error, format: .number.precision(.fractionLength(1))) cents"))
                        } else if let start = capture.monitor.trace.lazy.compactMap(\.frequencyHz).first,
                                let delta = try? Pitch.cents(actual: reading.frequencyHz, target: start) {
                            PitchMetricRow(title: "From first pitch", value: Text("\(delta, format: .number.precision(.fractionLength(1))) cents"))
                        }
                    } else {
                        Text("No reliable pitch yet").foregroundStyle(Color.pitchMuted)
                    }
                    Divider()
                    MonitorTrace(points: capture.monitor.trace, target: capture.monitor.targetHz, tolerance: tolerance)
                    Text("The trace shows the last five seconds. Gaps mean there is no reliable reading.")
                        .font(.caption)
                        .foregroundStyle(Color.pitchMuted)
                    if let candidate = capture.monitor.comfortableAnchorCandidateHz {
                        Button("Save comfortable anchor on this device") {
                            if let current = capture.monitor.comfortableAnchorCandidateHz { anchor = current }
                        }
                        .buttonStyle(PitchActionStyle(role: .secondary))
                        .accessibilityIdentifier("monitor-save")
                        Text("Steady pitch candidate: \(candidate, format: .number.precision(.fractionLength(2))) Hz")
                            .font(.footnote)
                            .foregroundStyle(Color.pitchMuted)
                    }
                }
                .padding()
                .pitchPanel()
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Optional pitch target").font(.headline).accessibilityAddTraits(.isHeader)
                Text("Choose a note").font(.subheadline)
                Picker("Choose a note", selection: noteSelection) {
                    Text("Custom").tag("")
                    ForEach(Self.notes, id: \.midi) { note in
                        Text("\(note.name) · \(note.frequency, format: .number.precision(.fractionLength(2))) Hz")
                            .tag(String(note.frequency))
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.large)
                .frame(minHeight: 44)
                .accessibilityIdentifier("monitor-note-picker")
                field.textFieldStyle(.roundedBorder).frame(minHeight: 44)
                if invalidTarget { Text("Enter a target between 65 and 1000 Hz.").foregroundStyle(Color.pitchMuted) }
                Text("Tolerance (cents)").font(.subheadline)
                Picker("Tolerance (cents)", selection: $tolerance) {
                    ForEach([10, 25, 50, 100], id: \.self) { value in
                        Text(verbatim: "±\(value)").tag(value)
                    }
                }
                .pickerStyle(.menu)
                .controlSize(.large)
                .disabled(capture.monitor.targetHz == nil)
                .frame(minHeight: 44)
                if (65...1000).contains(anchor) {
                    Button("Use saved anchor: \(anchor, format: .number.precision(.fractionLength(2))) Hz") {
                        target = String(anchor)
                    }
                    .buttonStyle(PitchActionStyle(role: .secondary))
                    .accessibilityIdentifier("monitor-use")
                    Button("Forget anchor", role: .destructive) {
                        anchor = 0
                        target = ""
                        invalidTarget = false
                        capture.setTarget(nil)
                    }
                    .controlSize(.large)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("monitor-forget")
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .pitchPanel()
            Text("Stop and rest if you feel discomfort, pain, fatigue or hoarseness.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
    }

    private var noteSelection: Binding<String> {
        Binding(get: {
            Self.notes.contains { String($0.frequency) == target } ? target : ""
        }, set: { chosen in
            editing = false
            target = chosen
        })
    }

    private var field: some View {
        TextField("Optional target (Hz)", text: $target)
            .keyboardType(.decimalPad)
            .focused($editing)
            .accessibilityIdentifier("monitor-target")
    }

    @ViewBuilder private var guidance: some View {
        if let error = capture.monitor.current?.targetErrorCents {
            let limit = Double(tolerance) + 1e-8
            if error > limit { Label("Sharp, ease down", systemImage: "arrow.down") }
            else if error < -limit { Label("Flat, ease up", systemImage: "arrow.up") }
            else { Label("In range, hold steady", systemImage: "checkmark") }
        }
    }

    private var status: LocalizedStringKey {
        switch capture.monitor.phase {
        case .idle: "Microphone off"
        case .awaitingPermission: "Waiting for microphone permission…"
        case .ready: "Starting microphone…"
        case .monitoring: "Hum gently"
        case .denied: "Microphone access was denied. You can change it in Settings."
        case .interrupted: "Microphone stopped. Tap Start to try again."
        }
    }
}

protocol PitchPlotSample {
    var elapsedMilliseconds: Double { get }
    var frequencyHz: Double? { get }
}

extension PitchPlotSample {
    // Web PitchPlot breaks the path at unvoiced samples and gaps over 60 ms.
    func connects(to previous: Self?) -> Bool {
        guard let previous, previous.frequencyHz != nil, frequencyHz != nil else { return false }
        return elapsedMilliseconds > previous.elapsedMilliseconds &&
            elapsedMilliseconds - previous.elapsedMilliseconds <= 60
    }
}

extension PitchMonitor.Point: PitchPlotSample {}
extension VocalResponseTrace.Observation: PitchPlotSample {
    var elapsedMilliseconds: Double { elapsedMs }
}

enum PitchPlotScale {
    // Match the Web plot's vertical headroom. Keep isolated samples clear of the border.
    static func offset(cents: Double, span: Double, height: Double) -> Double {
        cents / span * height * 75 / 160
    }

    static func x(milliseconds: Double, width: Double) -> Double {
        let inset = min(6, width / 2)
        return inset + milliseconds / 5_000 * (width - 2 * inset)
    }
}

struct MonitorTrace<Sample: PitchPlotSample>: View {
    let points: [Sample]
    let target: Double?
    let tolerance: Int

    var body: some View {
        let origin = max(0, (points.last?.elapsedMilliseconds ?? 0) - 5_000)
        let voiced = points.compactMap(\.frequencyHz)
        let reference = target ?? voiced.first
        let span = reference.map { ref in
            max(200, voiced.map { ceil(abs(12 * log2($0 / ref))) * 100 }.max() ?? 0)
        } ?? 200
        VStack(alignment: .leading, spacing: 6) {
            if let reference {
                Text("±\(Int(span)) cents · \(reference, format: .number.precision(.fractionLength(2))) Hz")
            }
            plot(reference: reference, span: span, origin: origin)
                .frame(height: 96)
            let start = Text("\(origin / 1000, format: .number.precision(.fractionLength(1))) s")
            let end = Text("\(origin / 1000 + 5, format: .number.precision(.fractionLength(1))) s")
            ViewThatFits(in: .horizontal) {
                HStack {
                    start.fixedSize(horizontal: true, vertical: false)
                    Spacer()
                    end.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 4) {
                    start
                    end
                }
            }
            .monospacedDigit()
            if let low = voiced.min(), let high = voiced.max() {
                Text("Range: \(low, format: .number.precision(.fractionLength(1)))–\(high, format: .number.precision(.fractionLength(1))) Hz")
            }
        }
        .font(.caption)
        .foregroundStyle(Color.pitchMuted)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("monitor-trace")
    }

    private func plot(reference: Double?, span: Double, origin: Double) -> some View {
        Canvas { context, size in
            guard let ref = reference, size.width.isFinite, size.height.isFinite,
                  size.width > 0, size.height > 0 else { return }
            let mid = size.height / 2
            if target != nil {
                let dy = PitchPlotScale.offset(cents: Double(tolerance), span: span, height: size.height)
                context.fill(Path(CGRect(x: 0, y: mid - dy, width: size.width, height: 2 * dy)),
                             with: .color(.pitch.opacity(0.14)))
            }
            var axis = Path()
            axis.move(to: CGPoint(x: 0, y: mid))
            axis.addLine(to: CGPoint(x: size.width, y: mid))
            context.stroke(axis, with: .color(.pitchMuted), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            var line = Path()
            var previous: Sample?
            for point in points {
                guard let frequency = point.frequencyHz else {
                    previous = nil
                    continue
                }
                let x = PitchPlotScale.x(milliseconds: point.elapsedMilliseconds - origin, width: size.width)
                let y = PitchPlotScale.offset(cents: 1200 * log2(frequency / ref), span: span, height: size.height)
                let place = CGPoint(x: x, y: mid - y)
                if point.connects(to: previous) {
                    line.addLine(to: place)
                } else {
                    line.move(to: place)
                    line.addLine(to: CGPoint(x: place.x + 0.1, y: place.y))
                }
                previous = point
            }
            context.stroke(line, with: .color(.pitch),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .background(Color.pitchSurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color.pitchRule, lineWidth: 1) }
    }
}
