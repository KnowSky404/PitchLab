import SwiftUI
import PitchLabCore

extension VocalControl.Motion {
    var title: LocalizedStringKey {
        switch self {
        case .up: "Glide up"
        case .down: "Glide down"
        case .arch: "Up then down"
        case .dip: "Down then up"
        case .steady: "Hold steady"
        }
    }
}

extension VocalRound.Feedback {
    var title: LocalizedStringKey {
        switch self {
        case .guided: "Guided"
        case .delayed: "Delayed feedback"
        case .unassisted: "Unassisted assessment"
        }
    }
}

struct VocalView: View {
    let matching: Bool
    @Environment(TonePlayer.self) private var player
    @Environment(VocalHistory.self) private var history
    @Environment(HistoryStore.self) private var records
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var type
    @Environment(PracticeFocus.self) private var focus: PracticeFocus?
    @Environment(\.scenePhase) private var scene
    @AppStorage("volume") private var volume = 0.35
    @AppStorage("monitorAnchorHz") private var anchor = 0.0
    @State private var source = MonitorSource()
    @State private var visible = false
    @State private var focusID = UUID()
    @State private var motion = VocalControl.Motion.up
    @State private var setup = MatchingSetup()
    @State private var practice: VocalPractice?
    @State private var choiceRevision = UUID()
    @State private var setupConsent: UUID?
    @State private var indicatorConsent: UUID?
    @State private var conditions: VocalConditionDraft?
    @State private var keepProgress = false
    @State private var prepareTraces = false
    @State private var retrySaveID: UUID?
    @FocusState private var editing: MatchingFields.Field?

    private var active: Bool {
        [.monitoring, .awaitingPermission, .ready].contains(source.monitor.phase)
    }

    private var pinsControls: Bool { active && height != .compact && !type.isAccessibilitySize }

    private var exercise: VocalRound.Exercise? {
        matching ? setup.exercise(anchor: anchor) : .control(motion)
    }

    private var title: LocalizedStringKey { matching ? "Vocal Pitch Matching" : "Pitch Control" }
    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if topTabs && !active {
                        Text(title).font(.title.bold()).accessibilityAddTraits(.isHeader)
                    }
                    if MonitorSource.usesSyntheticFixture {
                        Text("Simulation • Microphone not used")
                            .font(.footnote).foregroundStyle(Color.pitchMuted)
                            .accessibilityIdentifier("vocal-synthetic")
                    }
                    if active {
                        if let practice { response(practice) }
                        if !pinsControls { replayControl }
                    } else {
                        if let practice, let summary = VocalSummary(practice) {
                            Text("Round result", tableName: "VocalFeedback").font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                            let configured = summary.includingSetup(from: practice)
                            VocalSummaryView(summary: summary, current: practice)
                            if history.failed {
                                Text("Local history could not be read or saved.")
                            } else if history.visibleSummaries.contains(where: {
                                $0.id == summary.id && ($0.withoutPrivateDetails == summary || $0.withoutPrivateDetails == configured)
                            }) {
                                Label("Saved on this device", systemImage: "checkmark")
                                    .accessibilityIdentifier("vocal-saved")
                            } else {
                                Text("Save this round", tableName: "VocalFeedback").font(.headline)
                                    .accessibilityAddTraits(.isHeader)
                                let revision = choiceRevision
                                let draft = conditions
                                let authorizedSetup = setupConsent
                                if configured != nil {
                                    Toggle(isOn: Binding(
                                        get: { setupConsent == summary.id },
                                        set: { [revision = choiceRevision] enabled in
                                            guard visible, scene == .active, !active, choiceRevision == revision,
                                                  self.practice?.id == summary.id else { return }
                                            setupConsent = enabled ? summary.id : nil
                                        }
                                    )) {
                                        Text("Include this round’s setup", tableName: "VocalFeedback")
                                    }
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("vocal-setup-consent")
                                    Text("Stores the app volume, input sample rate and target settings locally, including any pitch list. Excluded from reports and sync.", tableName: "VocalFeedback")
                                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                                }
                                VocalConditionEditor(draft: Binding(
                                    get: { conditions },
                                    set: { updated in
                                        guard visible, scene == .active, !active, choiceRevision == revision,
                                              self.practice === practice, conditions?.id == draft?.id else { return }
                                        conditions = updated
                                    }
                                ))
                                if summary.includingIndicators(from: practice) != nil {
                                    Toggle(isOn: Binding(
                                        get: { indicatorConsent == summary.id },
                                        set: { enabled in
                                            guard visible, scene == .active, !active, choiceRevision == revision,
                                                  self.practice === practice else { return }
                                            choiceRevision = UUID()
                                            indicatorConsent = enabled ? summary.id : nil
                                        }
                                    )) {
                                        Text("Keep indicators without pitch traces", tableName: "VocalFeedback")
                                    }
                                    .frame(minHeight: 44)
                                    .accessibilityIdentifier("vocal-indicators-consent")
                                    Group {
                                        if matching {
                                            Text("Save initial error and time to hold locally. Excluded from reports and sync.", tableName: "VocalFeedback")
                                        } else {
                                            Text("Save the direction or steady result locally. Excluded from reports and sync.", tableName: "VocalFeedback")
                                        }
                                    }
                                    .font(.footnote).foregroundStyle(Color.pitchMuted)
                                }
                                if practice.traceOffer {
                                    Text("Saved traces can show these indicators and reveal your vocal range. They stay in local history, outside reports and sync.", tableName: "VocalFeedback")
                                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                                    Button {
                                        guard revision == choiceRevision, draft == conditions, authorizedSetup == setupConsent else { return }
                                        save(summary, from: practice, withTraces: true)
                                    } label: {
                                        Text("Save summary and traces on this device", tableName: "VocalFeedback")
                                            .font(.headline).fixedSize(horizontal: false, vertical: true)
                                            .frame(maxWidth: .infinity, minHeight: 34)
                                    }
                                    .buttonStyle(PitchActionStyle(role: .secondary))
                                    .disabled(draft?.values.valid == false)
                                    .accessibilityIdentifier("vocal-save-traces")
                                }
                                Button {
                                    guard revision == choiceRevision, draft == conditions, authorizedSetup == setupConsent else { return }
                                    save(summary, from: practice, withTraces: false)
                                } label: {
                                    Group {
                                        if practice.traceOffer {
                                            Text("Save without traces", tableName: "VocalFeedback")
                                        } else {
                                            Text("Save summary on this device")
                                        }
                                    }
                                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, minHeight: 34)
                                }
                                .buttonStyle(PitchActionStyle(solid: true))
                                .disabled(draft?.values.valid == false)
                                .accessibilityIdentifier("vocal-save")
                                if retrySaveID == summary.id {
                                    Text("Not saved. Temporary traces were discarded. Finish any export and try saving the summary again.", tableName: "VocalFeedback")
                                        .foregroundStyle(Color.pitchNegative)
                                        .accessibilityIdentifier("vocal-save-retry")
                                }
                                Text("Keeps the latest 50 saved vocal summaries on this device only.")
                                    .font(.footnote).foregroundStyle(Color.pitchMuted)
                            }
                            Divider().overlay(Color.pitchRule)
                            Text("Next exercise", tableName: "VocalFeedback").font(.title2.bold())
                                .accessibilityAddTraits(.isHeader)
                        }
                        setupControls
                    }
                    Text("Stop and rest if you feel discomfort, pain, fatigue or hoarseness.")
                        .font(.footnote).foregroundStyle(Color.pitchMuted)
                }
                .frame(maxWidth: 680, alignment: .leading)
                .padding()
                .frame(maxWidth: .infinity)
                .id("vocal-top")
            }
            .onChange(of: active) { proxy.scrollTo("vocal-top", anchor: .top) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsControls {
                VStack(spacing: 0) {
                    Divider().overlay(Color.pitchRule)
                    focusActions(stacked: type >= .xxLarge)
                        .padding(.horizontal, 20).padding(.vertical, 10)
                        .frame(maxWidth: 680).frame(maxWidth: .infinity)
                }
                .background(Color.pitchSurface)
            }
        }
        .pitchPage()
        .navigationTitle(topTabs && !active ? Text(verbatim: "") : Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(active)
        .scrollDismissesKeyboard(.immediately)
        .toolbar {
            // A microphone needs an immediately reachable stop even at
            // maximum Dynamic Type or compact height. Keep the native
            // toolbar escape here; no duplicate inline Stop is created.
            if active && !pinsControls {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Stop microphone", systemImage: "stop.circle.fill", role: .destructive) { source.stop() }
                        .labelStyle(.iconOnly)
                        .tint(Color.pitchNegative)
                        .accessibilityIdentifier("vocal-stop")
                }
            } else if !active && editing != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { editing = nil }
                        .accessibilityIdentifier("vocal-done")
                }
            }
        }
        .onAppear {
            visible = true
            source.setForeground(scene == .active)
            updateFocus()
        }
        .onChange(of: active) { updateFocus() }
        .onDisappear {
            clearChoices()
            visible = false
            focus?.release(focusID)
            source.setForeground(false)
        }
        .onChange(of: scene) {
            if scene != .active { clearChoices() }
            source.setForeground(visible && scene == .active)
        }
        .onChange(of: volume) { if active { source.stop() } }
    }

    private func updateFocus() {
        if visible && active { focus?.acquire(focusID) }
        else { focus?.release(focusID) }
    }

    private func clearChoices() {
        // An old SwiftUI binding may still dispatch after a new round or a foreground transition.
        choiceRevision = UUID()
        keepProgress = false
        prepareTraces = false
        setupConsent = nil
        indicatorConsent = nil
        conditions = nil
        practice?.discardTraces()
    }

    private func save(_ summary: VocalSummary, from session: VocalPractice, withTraces: Bool) {
        guard visible, scene == .active, !active, practice === session, session.id == summary.id,
              conditions?.values.valid != false else { return }
        let item = setupConsent == summary.id ? summary.includingSetup(from: session) : summary
        choiceRevision = UUID()
        setupConsent = nil
        var selected = withTraces ? item?.includingTraces(from: session) : item
        // A retained scoring window already supports the same validated readings.
        if !withTraces, indicatorConsent == summary.id {
            selected = selected?.includingIndicators(from: session)
        }
        indicatorConsent = nil
        if let conditions { selected = selected?.includingConditions(conditions.values) }
        conditions = nil
        session.discardTraces()
        retrySaveID = selected.map { records.saveVocal($0, vocals: history) } == true ? nil : summary.id
    }

    @ViewBuilder private var setupControls: some View {
        if matching {
            Text("Choose a comfortable pitch. Wear headphones, listen, then hum for five seconds.")
            MatchingFields(setup: $setup, anchor: anchor, editing: $editing)
            if exercise == nil {
                Text("Use 65–1000 Hz, ordered bounds and up to 32 pitches inside the range.")
                    .foregroundStyle(Color.pitchNegative)
            }
        } else {
            Text("Glide gently or hold steady for five seconds. Reverse halfway for a two-way glide. Keep the same volume.")
            Picker("Exercise", selection: $motion) {
                ForEach(VocalControl.Motion.allCases, id: \.self) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.menu)
            .controlSize(.large)
            .accessibilityIdentifier("vocal-motion")
        }
        Text("Start uses the microphone for on-device pitch analysis. Audio is never saved or sent.", tableName: "VocalFeedback")
            .font(.subheadline).foregroundStyle(Color.pitchMuted)
        Text("Optional local data", tableName: "VocalFeedback")
            .font(.headline).accessibilityAddTraits(.isHeader)
        Toggle(isOn: Binding(
            get: { prepareTraces },
            set: { [revision = choiceRevision] enabled in
                guard visible, scene == .active, !active, revision == choiceRevision else { return }
                prepareTraces = enabled
            }
        )) {
            Text("Keep pitch traces for this round", tableName: "VocalFeedback")
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("vocal-trace-consent")
        Text("Keeps pitch and timing in memory until you leave or start again. Choose separately after finishing to save on this device.", tableName: "VocalFeedback")
            .font(.footnote).foregroundStyle(Color.pitchMuted)
        Toggle(isOn: Binding(
            get: { keepProgress },
            set: { [revision = choiceRevision] enabled in
                guard visible, scene == .active, !active, revision == choiceRevision else { return }
                keepProgress = enabled
            }
        )) {
            Text("Keep progress if this exercise ends early", tableName: "Attempts")
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("vocal-keep-progress")
        if keepProgress {
            Text("This session only. Save an ID, start time, exercise, status, stage, elapsed time and counts on this device. No pitch, audio, scores, sync or export. Delete in History. Limit 32.", tableName: "Attempts")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
        if practice?.checkpointFailed == true {
            Text("Couldn’t update unfinished rounds. Check History for an earlier checkpoint or a full log.", tableName: "Attempts")
                .foregroundStyle(Color.pitchNegative)
        }
        if source.permissionPaused {
            Text("Permission paused setup. Tap Start again to continue.")
        } else if source.monitor.phase == .denied {
            Text("Microphone access was denied. You can change it in Settings.")
        } else if source.monitor.phase == .interrupted {
            Text("Microphone stopped. Tap Start to try again.")
        }
        if source.audioRestorationFailed {
            Text("Microphone stopped, but the audio session could not be fully restored.")
        }
        Button {
            guard visible, scene == .active, !active, let exercise else { return }
            editing = nil
            let session = VocalPractice(exercise: exercise, volume: volume, retainDerivedTraces: prepareTraces,
                                        unfinished: keepProgress ? history.attempts : nil)
            clearChoices()
            practice = session
            source.start(player: player, exercise: session)
        } label: {
            Text("Start exercise").font(.headline).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(PitchActionStyle(solid: true))
        .disabled(!visible || scene != .active || exercise == nil)
        .accessibilityIdentifier("vocal-start")
    }

    /// The capture owner and trial clock remain in VocalPractice/MonitorSource.
    /// These controls render only the actions already offered by that owner.
    private func focusActions(stacked: Bool) -> some View {
        let arrangement = stacked ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        return arrangement {
            Button(role: .destructive) { source.stop() } label: {
                Label("Stop microphone", systemImage: "stop.circle.fill")
                    .font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.pitchNegative)
            .accessibilityIdentifier("vocal-stop")
            if let practice, practice.phase == .responding, practice.canReplay {
                replayControl
            } else if !stacked {
                Color.clear.frame(height: 50).frame(maxWidth: .infinity).accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder private var replayControl: some View {
        if let practice, practice.phase == .responding, practice.canReplay {
            Button { source.replay() } label: {
                Text("Replay once and restart").font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(PitchActionStyle(role: .secondary, solid: true))
            .accessibilityIdentifier("vocal-replay")
        }
    }

    @ViewBuilder private func response(_ session: VocalPractice) -> some View {
        Text("Trial \(session.trial) of \(session.count)")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.pitchMuted)
            .accessibilityIdentifier("vocal-trial")
        VStack(spacing: 12) {
            switch session.phase {
            case .ready:
                Image(systemName: "mic").font(.title2)
                    .foregroundStyle(Color.pitch).accessibilityHidden(true)
                Text("Waiting for microphone permission…")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            case .reference, .guarding:
                Image(systemName: "headphones").font(.title2)
                    .foregroundStyle(Color.pitch).accessibilityHidden(true)
                Text("Listen to the reference")
                    .font(.title2.bold()).accessibilityAddTraits(.isHeader)
            case .responding:
                Image(systemName: "mic.fill").font(.title2)
                    .foregroundStyle(Color.pitch).accessibilityHidden(true)
                Text(cue(session)).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("vocal-respond")
                ProgressView(value: session.elapsedMs, total: 5_000) {
                    Text("\(session.elapsedMs / 1000, format: .number.precision(.fractionLength(1))) s")
                        .monospacedDigit()
                }
            case .cancelled, .finished:
                EmptyView()
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(18).pitchPanel()
        if session.displayLive {
            guidance(session)
        }
    }

    private func cue(_ session: VocalPractice) -> LocalizedStringKey {
        guard case let .control(value) = session.exercise else { return "Hum gently" }
        switch value {
        case .arch: return session.elapsedMs < 2500 ? "Glide up" : "Glide down"
        case .dip: return session.elapsedMs < 2500 ? "Glide down" : "Glide up"
        default: return value.title
        }
    }

    private func guidance(_ session: VocalPractice) -> some View {
        let reading = source.monitor.current
        let trace = source.monitor.trace
        let target = session.displayedTarget
        let reference = target ?? trace.lazy.compactMap(\.frequencyHz).first
        return VStack(alignment: .leading, spacing: 12) {
            if let target {
                PitchMetricRow(title: "Target frequency",
                               value: Text("\(target, format: .number.precision(.fractionLength(2))) Hz"))
            }
            if let reading {
                PitchMetricRow(title: "Estimated pitch",
                               value: Text("\(reading.frequencyHz, format: .number.precision(.fractionLength(1))) Hz"))
                if let reference, let delta = try? Pitch.cents(actual: reading.frequencyHz, target: reference) {
                    PitchMetricRow(title: target == nil ? "From first pitch" : "Target error",
                                   value: Text("\(delta, format: .number.precision(.fractionLength(1))) cents"))
                    if target != nil {
                        let limit = Double(setup.tolerance.rawValue) + 1e-8
                        if delta > limit { Label("Sharp, ease down", systemImage: "arrow.down") }
                        else if delta < -limit { Label("Flat, ease up", systemImage: "arrow.up") }
                        else { Label("In range, hold steady", systemImage: "checkmark") }
                    }
                }
            } else {
                Text("No reliable pitch yet")
            }
            if !matching, !trace.isEmpty {
                PitchMetricRow(title: "Voiced frames",
                               value: Text(Double(trace.compactMap(\.frequencyHz).count) / Double(trace.count), format: .percent))
            }
            MonitorTrace(points: trace, target: target, tolerance: setup.tolerance.rawValue)
        }
        .monospacedDigit()
        .padding()
        .pitchPanel()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("vocal-live")
    }
}
