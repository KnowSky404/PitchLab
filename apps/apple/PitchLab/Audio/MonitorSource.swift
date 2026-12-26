import AVFoundation
import Observation
import UIKit
import os
import PitchLabCore
import Synchronization

/// One bounded allocation. The audio callback never waits for the consumer,
/// allocates a chunk, schedules tasks, runs the detector or publishes UI state.
final class MonitorMailbox: Sendable {
    // AVAudioEngine can deliver more than the requested tap size, e.g. 9,600
    // samples at 96 kHz. Bound the backlog separately from core chunk size.
    static let capacity = 32_768
    enum Batch { case empty, samples([Float]), lost }
    private struct State: Sendable {
        var samples = [Float](repeating: 0, count: MonitorMailbox.capacity)
        var count = 0
        var nextTime: Int64?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let lost = Atomic(false)

    func offer(_ samples: UnsafeBufferPointer<Float>, sampleTime: Int64) {
        guard !lost.load(ordering: .relaxed) else { return }
        guard samples.count > 0 else { return }
        // The borrowed AVAudioPCMBuffer storage is only read synchronously.
        let accepted = state.withLockIfAvailableUnchecked { storage in
            let (next, overflow) = sampleTime.addingReportingOverflow(Int64(samples.count))
            guard !overflow, storage.nextTime.map({ $0 == sampleTime }) ?? true,
                  samples.count <= storage.samples.count - storage.count,
                  let source = samples.baseAddress else { return false }
            let offset = storage.count
            storage.samples.withUnsafeMutableBufferPointer { destination in
                destination.baseAddress?.advanced(by: offset).update(
                    from: source, count: samples.count
                )
            }
            storage.count += samples.count
            storage.nextTime = next
            return true
        }
        if accepted != true { invalidate() }
    }

    func invalidate() { lost.store(true, ordering: .relaxed) }

    func take() -> Batch {
        guard !lost.load(ordering: .relaxed) else { return .lost }
        let batch = state.withLock { storage -> Batch in
            guard storage.count > 0 else { return .empty }
            let copy = Array(storage.samples.prefix(storage.count))
            storage.count = 0
            return .samples(copy)
        }
        // An overlapping producer may flag a lost block while we read.
        return lost.load(ordering: .relaxed) ? .lost : batch
    }
}

/// A temporary category change belongs to one exclusive app audio lease.
/// The closures allow failure/ownership tests without an audio session.
struct MonitorAudioRestoration<Configuration: Equatable> {
    private let original: Configuration
    private var applied: Configuration?
    private var mayBeActive = false

    init(original: Configuration) { self.original = original }

    mutating func activate(
        desired: Configuration, read: () -> Configuration,
        apply: (Configuration) throws -> Void, activate: () throws -> Void
    ) throws {
        // If the setter throws after applying the requested category, it is
        // still ours to restore. Do not guess at any different observed value.
        applied = desired
        try apply(desired)
        applied = read()
        // Track even a failed activation: the SDK may have partly activated.
        mayBeActive = true
        try activate()
    }

    /// Best-effort restoration tries both operations, reporting failure.
    /// Never touch another lease or a configuration changed by another owner.
    func restore(
        ownsLease: () -> Bool, read: () -> Configuration,
        deactivate: () throws -> Void, apply: (Configuration) throws -> Void
    ) -> Bool {
        guard let applied else { return true }
        guard ownsLease() else { return false }
        let before = read()
        if before == original, before != applied { return !mayBeActive }
        guard before == applied else { return false }

        var success = true
        if mayBeActive {
            do { try deactivate() } catch { success = false }
        }
        guard ownsLease(), read() == applied else { return false }
        if original != applied {
            do { try apply(original) } catch { success = false }
            if read() != original { success = false }
        }
        return success
    }
}

private struct MonitorSessionConfiguration: Equatable {
    let category: AVAudioSession.Category
    let mode: AVAudioSession.Mode
    let options: AVAudioSession.CategoryOptions

    static let matching = Self(category: .playAndRecord, mode: .measurement, options: [])
    static let recording = Self(category: .record, mode: .measurement, options: [])

    init(category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) {
        self.category = category
        self.mode = mode
        self.options = options
    }

    init(_ session: AVAudioSession) {
        self.init(category: session.category, mode: session.mode, options: session.categoryOptions)
    }

    func apply(to session: AVAudioSession) throws {
        try session.setCategory(category, mode: mode, options: options)
    }
}

// Serialize YIN away from the render thread and the main actor. At most one
// batch is in flight. A stopped session drops its worker and all PCM state.
actor MonitorAnalysis {
    private var state: PitchMonitor
    init?(_ grant: PitchMonitor, token: PitchMonitor.Token, sampleRate: Double) {
        guard grant.phase == .ready else { return nil }
        state = grant
        _ = state.receive(.started(token, sampleRate: sampleRate))
        guard state.phase == .monitoring else { return nil }
    }

    var snapshot: PitchMonitor.Snapshot { state.snapshot }

    enum Result: Sendable {
        case empty, lost
        case reading(PitchMonitor.Snapshot)
    }

    func drain(_ mailbox: MonitorMailbox, token: PitchMonitor.Token) -> Result {
        guard !Task.isCancelled else { return .lost }
        switch mailbox.take() {
        case .empty: return .empty
        case .lost: return .lost
        case let .samples(pcm): return .reading(analyze(pcm, token: token))
        }
    }

    private func analyze(_ pcm: [Float], token: PitchMonitor.Token) -> PitchMonitor.Snapshot {
        let limit = PitchCaptureSession.maxChunkSamples
        for offset in stride(from: 0, to: pcm.count, by: limit) {
            if Task.isCancelled { break }
            let chunk = Array(pcm[offset..<min(offset + limit, pcm.count)])
            if case .stopSource? = state.receive(.samples(token, chunk)) { break }
        }
        return state.snapshot
    }
}

@MainActor @Observable
final class MonitorSource {
    // This reducer only handles authorization, target and lifecycle events.
    // Only the analysis actor receives started/samples and allocates PCM state.
    @ObservationIgnored private var control = PitchMonitor()
    private(set) var monitor = PitchMonitor().snapshot
    private(set) var audioRestorationFailed = false
    private(set) var permissionPaused = false
    @ObservationIgnored private var player: TonePlayer?
    @ObservationIgnored private var token: PitchMonitor.Token?
    @ObservationIgnored private var lease: UUID?
    @ObservationIgnored private var launch: Task<Void, Never>?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var tapInstalled = false
    @ObservationIgnored private var restoration: MonitorAudioRestoration<MonitorSessionConfiguration>?
    @ObservationIgnored private var mailbox: MonitorMailbox?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    @ObservationIgnored private var exercise: VocalPractice?
    @ObservationIgnored private var reference: AVAudioPlayer?
    @ObservationIgnored private var referenceTask: Task<Void, Never>?

    static var usesSyntheticFixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let env = ProcessInfo.processInfo.environment
        return UUID(uuidString: env["PITCHLAB_TEST_HISTORY"] ?? "") != nil &&
            ["tone", "deny", "silence", "trickle"].contains(env["PITCHLAB_SYNTHETIC_MONITOR"] ?? "")
        #else
        false
        #endif
    }

    static var isAvailable: Bool {
        if usesSyntheticFixture { return true }
        guard let rationale = Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") as? String else {
            return false
        }
        return !rationale.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func setForeground(_ foreground: Bool) {
        if !foreground && monitor.phase == .awaitingPermission { permissionPaused = true }
        if case .stopSource? = control.setForeground(foreground) { cleanup() }
        if !foreground { monitor = control.snapshot }
    }

    func start(player: TonePlayer, exercise: VocalPractice? = nil) {
        guard Self.isAvailable, UIApplication.shared.applicationState == .active,
              case let .requestPermission(token)? = control.requestStart() else { return }
        monitor = control.snapshot
        self.exercise = exercise
        permissionPaused = false
        self.token = token
        #if DEBUG && targetEnvironment(simulator)
        if Self.usesSyntheticFixture {
            if ProcessInfo.processInfo.environment["PITCHLAB_SYNTHETIC_MONITOR"] == "deny" {
                _ = control.receive(.permission(token, granted: false))
                cleanup()
                return
            }
            let rate = 16_000.0
            _ = control.receive(.permission(token, granted: true))
            if let exercise {
                monitor = control.snapshot
                advance(exercise.start(), token: token)
                return
            }
            guard let analysis = MonitorAnalysis(control, token: token, sampleRate: rate) else {
                interrupt(token)
                return
            }
            let sine = (0..<1600).map { i in
                Float(0.35 * sin(2 * Double.pi * 440 * Double(i) / rate))
            }
            let box = MonitorMailbox()
            mailbox = box
            for i in 0..<10 {
                sine.withUnsafeBufferPointer { box.offer($0, sampleTime: Int64(i * sine.count)) }
            }
            consume(box, analysis: analysis, token: token)
            return
        }
        #endif
        self.player = player
        audioRestorationFailed = false
        launch = Task { [weak self] in
            guard !Task.isCancelled, self?.token == token else { return }
            let granted = await AVAudioApplication.requestRecordPermission()
            guard !Task.isCancelled, let self, self.token == token else { return }
            guard case .startSource? = self.control.receive(.permission(token, granted: granted)) else {
                self.cleanup()
                return
            }
            self.monitor = self.control.snapshot
            let lease = UUID()
            self.lease = lease
            guard await player.reserveForMonitor(lease), !Task.isCancelled, self.token == token,
                  UIApplication.shared.applicationState == .active else {
                // Stop may have replaced this session while playback was winding down.
                player.releaseMonitor(lease)
                if self.token == token { self.interrupt(token) }
                return
            }
            do { try self.open(token) } catch { self.interrupt(token) }
        }
    }

    func stop() {
        _ = control.stop()
        cleanup()
    }

    @discardableResult
    func setTarget(_ hz: Double?) -> Bool {
        guard control.setTarget(hz: hz) else { return false }
        monitor = control.presentation(of: monitor) ?? control.snapshot
        return true
    }

    private func open(_ token: PitchMonitor.Token) throws {
        let session = AVAudioSession.sharedInstance()
        restoration = MonitorAudioRestoration(original: MonitorSessionConfiguration(session))
        try restoration?.activate(
            desired: exercise?.isMatching == true ? .matching : .recording, read: { MonitorSessionConfiguration(session) },
            apply: { try $0.apply(to: session) }, activate: { try session.setActive(true) }
        )
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32,
              !format.isInterleaved else { throw CaptureFailure.invalidFormat }
        guard (16_000...96_000).contains(format.sampleRate) else { throw CaptureFailure.invalidFormat }
        observeChanges(token, engine: engine)
        if let exercise {
            advance(exercise.start(), token: token)
        } else {
            try listen(token)
        }
    }

    // Prove input can start before playing a reference. Drop every buffer
    // during the cue and guard. No analysis worker or response clock yet.
    private func primeInput() throws {
        #if DEBUG && targetEnvironment(simulator)
        if Self.usesSyntheticFixture { return }
        #endif
        guard let engine, !tapInstalled else { throw CaptureFailure.invalidFormat }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32,
              !format.isInterleaved, (16_000...96_000).contains(format.sampleRate)
        else { throw CaptureFailure.invalidFormat }
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable _, _ in }
        tapInstalled = true
        engine.prepare()
        try engine.start()
        guard engine.isRunning else { throw CaptureFailure.invalidFormat }
    }

    private func listen(_ token: PitchMonitor.Token) throws {
        let mailbox = MonitorMailbox()
        self.mailbox = mailbox
        #if DEBUG && targetEnvironment(simulator)
        if Self.usesSyntheticFixture {
            guard let analysis = MonitorAnalysis(control, token: token, sampleRate: 16_000) else {
                throw CaptureFailure.invalidFormat
            }
            exercise?.noteInputRate(16_000)
            consume(mailbox, analysis: analysis, token: token)
            return
        }
        #endif
        guard let engine else { throw CaptureFailure.invalidFormat }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.commonFormat == .pcmFormatFloat32,
              !format.isInterleaved,
              let analysis = MonitorAnalysis(control, token: token, sampleRate: format.sampleRate) else {
            throw CaptureFailure.invalidFormat
        }

        if tapInstalled {
            guard engine.isRunning else { throw CaptureFailure.invalidFormat }
            input.removeTap(onBus: 0)
            tapInstalled = false
        }
        let sampleRate = format.sampleRate
        exercise?.noteInputRate(sampleRate)
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, time in
            guard time.isSampleTimeValid, buffer.format.sampleRate == sampleRate,
                  let channel = buffer.floatChannelData?[0], !buffer.format.isInterleaved else {
                mailbox.invalidate()
                return
            }
            mailbox.offer(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)), sampleTime: time.sampleTime)
        }
        tapInstalled = true
        if !engine.isRunning {
            engine.prepare()
            try engine.start()
        }
        consume(mailbox, analysis: analysis, token: token)
    }

    private func consume(_ mailbox: MonitorMailbox, analysis: MonitorAnalysis, token: PitchMonitor.Token) {
        // A trickle of samples must not extend a five-second exercise
        // indefinitely. Allow two seconds for startup, buffering and analysis.
        let deadline = exercise == nil ? nil : ContinuousClock.now.advanced(by: .seconds(7))
        poll = Task { [weak self] in
            let first = await analysis.snapshot
            guard !Task.isCancelled, self?.token == token else { return }
            guard let initial = self?.control.presentation(of: first) else {
                self?.interrupt(token)
                return
            }
            self?.monitor = initial
            let clock = ContinuousClock()
            var lastInput = clock.now
            #if DEBUG && targetEnvironment(simulator)
            var fixtureIndex = 0
            let fixtureStart = clock.now
            let fixture = ProcessInfo.processInfo.environment["PITCHLAB_SYNTHETIC_MONITOR"]
            let interval = fixture == "trickle" ? 1_000 : 100
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
                guard !Task.isCancelled, let self, self.token == token else { return }
                #if DEBUG && targetEnvironment(simulator)
                if Self.usesSyntheticFixture, self.exercise != nil,
                   fixtureStart.duration(to: clock.now) >= .milliseconds(interval * (fixtureIndex + 1)) {
                    let silent = fixture == "silence"
                    let frame = (0..<1600).map { i in
                        silent ? Float.zero : Float(0.35 * sin(2 * Double.pi * 440 * Double(i) / 16_000))
                    }
                    frame.withUnsafeBufferPointer { mailbox.offer($0, sampleTime: Int64(fixtureIndex * 1600)) }
                    fixtureIndex += 1
                }
                #endif
                let result = await analysis.drain(mailbox, token: token)
                guard !Task.isCancelled, self.token == token else { return }
                guard UIApplication.shared.applicationState == .active,
                      deadline.map({ ContinuousClock.now < $0 }) ?? true else {
                    self.interrupt(token)
                    return
                }
                switch result {
                case .lost:
                    self.interrupt(token)
                    return
                case .empty:
                    if Self.usesSyntheticFixture { continue }
                    if lastInput.duration(to: clock.now) >= .seconds(2) {
                        self.interrupt(token)
                        return
                    }
                case let .reading(update):
                    lastInput = clock.now
                    guard let display = self.control.presentation(of: update) else {
                        self.interrupt(token)
                        return
                    }
                    if let exercise = self.exercise {
                        if let effect = exercise.accept(display.trace) {
                            self.advance(effect, token: token)
                            return
                        }
                        if exercise.displayLive { self.monitor = display }
                    } else {
                        self.monitor = display
                    }
                }
            }
        }
    }

    func replay() {
        guard let token, let effect = exercise?.replay() else { return }
        advance(effect, token: token)
    }

    private func pauseInput() {
        poll?.cancel()
        poll = nil
        mailbox?.invalidate()
        mailbox = nil
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0) }
        engine?.stop()
        tapInstalled = false
    }

    private func advance(_ effect: VocalRound.Effect?, token: PitchMonitor.Token) {
        guard self.token == token, let exercise else { return }
        guard let effect, UIApplication.shared.applicationState == .active else {
            interrupt(token)
            return
        }
        switch effect {
        case let .play(id, hz):
            pauseInput()
            do { try primeInput() } catch { interrupt(token); return }
            exercise.inputOpened()
            monitor = control.snapshot
            referenceTask = Task { [weak self] in
                guard let self, self.token == token, !Task.isCancelled else { return }
                let natural = await self.playReference(hz, volume: exercise.volume, token: token)
                guard !Task.isCancelled, self.token == token, natural,
                      case let .wait(_, milliseconds)? = exercise.playbackEnded(id) else {
                    self.interrupt(token)
                    return
                }
                do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
                guard !Task.isCancelled, self.token == token else { return }
                self.advance(exercise.guardElapsed(id), token: token)
            }
        case .listen:
            do {
                try listen(token)
                exercise.inputOpened()
            } catch { interrupt(token) }
        case .close:
            if exercise.confirmCompletion() { stop() } else { interrupt(token) }
        case .wait:
            interrupt(token) // Only a natural playback callback may start the guard.
        }
    }

    private func playReference(_ hz: Double, volume: Double, token: PitchMonitor.Token) async -> Bool {
        guard let tone = ReferenceTone(matchingHz: hz, volume: volume) else { return false }
        #if DEBUG && targetEnvironment(simulator)
        if Self.usesSyntheticFixture {
            try? await Task.sleep(for: .milliseconds(VocalRound.referenceMs))
            return !Task.isCancelled
        }
        #endif
        let data = await Task.detached { tone.waveData() }.value
        guard self.token == token, !Task.isCancelled, UIApplication.shared.applicationState == .active,
              engine?.isRunning == true,
              let player = try? AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue) else {
            return false
        }
        let (events, signal) = AsyncStream<Bool>.makeStream()
        let delegate = PlaybackDelegate(signal)
        player.delegate = delegate
        reference = player
        let timeout = Task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            signal.finish()
        }
        defer {
            timeout.cancel()
            withExtendedLifetime(delegate) { player.delegate = nil }
            player.stop()
            if reference === player { reference = nil }
        }
        guard player.play() else { return false }
        for await success in events { return success }
        return false
    }

    private func observeChanges(_ token: PitchMonitor.Token, engine: AVAudioEngine) {
        let names: [Notification.Name] = [
            AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
            AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification,
            .AVAudioEngineConfigurationChange
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(
                forName: name, object: name == .AVAudioEngineConfigurationChange ? engine : nil, queue: .main
            ) { [weak self] event in
                if name == AVAudioSession.routeChangeNotification,
                   let value = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   AVAudioSession.RouteChangeReason(rawValue: value) == .categoryChange { return }
                if name == AVAudioSession.interruptionNotification,
                   let value = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   AVAudioSession.InterruptionType(rawValue: value) == .ended { return }
                MainActor.assumeIsolated { self?.interrupt(token) }
            }
        }
    }

    private func interrupt(_ token: PitchMonitor.Token) {
        guard self.token == token else { return }
        _ = control.receive(.interrupted(token))
        cleanup(interrupted: true)
    }

    private func cleanup(interrupted: Bool = false) {
        // An audio callback may see inactivity before SwiftUI delivers the
        // scene change. Capture that fact before releasing the route.
        let foreground = UIApplication.shared.applicationState == .active
        monitor = control.snapshot
        token = nil
        launch?.cancel()
        launch = nil
        referenceTask?.cancel()
        referenceTask = nil
        reference?.stop()
        reference = nil
        let ending = exercise
        exercise = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        pauseInput()
        engine = nil
        if let restoration {
            let session = AVAudioSession.sharedInstance()
            audioRestorationFailed = !restoration.restore(
                ownsLease: { self.lease.map { self.player?.ownsMonitor($0) == true } ?? false },
                read: { MonitorSessionConfiguration(session) },
                deactivate: { try session.setActive(false, options: .notifyOthersOnDeactivation) },
                apply: { try $0.apply(to: session) }
            )
            self.restoration = nil
        }
        if let lease { player?.releaseMonitor(lease) }
        lease = nil
        player = nil
        ending?.finishCheckpoint(interrupted: interrupted, foreground: foreground)
        ending?.cancel()
    }

    private enum CaptureFailure: Error { case invalidFormat }
}
