import AVFoundation
import Observation

/// Each player gets its own result stream. A late callback cannot complete a replacement.
final class PlaybackDelegate: NSObject, AVAudioPlayerDelegate {
    nonisolated let result: AsyncStream<Bool>.Continuation

    nonisolated init(_ result: AsyncStream<Bool>.Continuation) {
        self.result = result
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        result.yield(flag)
        result.finish()
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        result.finish()
    }
}

enum ToneRequest: Sendable {
    case reference(ReferenceTone)
    case schedule(ToneSchedule)

    func waveData() throws -> Data {
        switch self {
        case .reference(let tone): tone.waveData()
        case .schedule(let plan): try plan.waveData()
        }
    }

    func watchdog(decodedSeconds: Double) throws -> Duration {
        guard case .schedule(let plan) = self else { return .seconds(4) }
        let frames = decodedSeconds * Double(ToneWave.rate)
        guard decodedSeconds > 0, decodedSeconds <= 20,
              abs(frames - Double(plan.frameCount)) < 0.5 else { throw ToneSchedule.Invalid.timing }
        return .seconds(decodedSeconds) + .seconds(4)
    }
}

protocol ToneSink: Actor {
    var rendering: Bool { get }
    func play(_ tone: ToneRequest) async throws
    func stop(fade: Bool) async
    func releaseSession()
}

/// The system can activate a session inside AVAudioPlayer.play() too. Keep all
/// blocking output work, including synthesis, off the UI actor.
actor ToneOutput: ToneSink {
    private var player: AVAudioPlayer?
    private var active = false
    var rendering: Bool { player?.isPlaying == true }

    func play(_ tone: ToneRequest) async throws {
        #if DEBUG
        if SilentDirectionPlayback.session != nil {
            // Single-note previews require their own opt-in on an isolated simulator.
            if case .schedule(let plan) = tone {
                if SilentDirectionPlayback.rhythm, [160_000, 288_000].contains(plan.frameCount) {
                    _ = try plan.waveData()
                    let seconds = Double(plan.frameCount) / Double(ToneWave.rate)
                    try await SilentDirectionPlayback.waitForPair(duration: .seconds(seconds),
                                                                  deadline: tone.watchdog(decodedSeconds: seconds))
                    return
                }
                let preview = plan.frameCount == ToneWave.rate * 2 / 5
                let pair = plan.frameCount == ToneWave.rate
                let distance = plan.frameCount == ToneWave.rate * 26 / 10
                guard ((distance || pair) && SilentDirectionPlayback.gapPractice) ||
                      (pair && SilentDirectionPlayback.comparison) ||
                      ((preview || pair) && SilentDirectionPlayback.listening)
                else { throw PlaybackError.incomplete }
                _ = try plan.waveData()
                if distance {
                    try await SilentDirectionPlayback.waitForPair(duration: .milliseconds(2600))
                    return
                }
                if preview {
                    try await Task.sleep(for: .milliseconds(400))
                    try Task.checkCancellation()
                    return
                }
            }
            try await SilentDirectionPlayback.waitForPair()
            return
        }
        #endif
        let data = try tone.waveData()
        try Task.checkCancellation()
        if !active {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: .mixWithOthers)
            try session.setActive(true)
            active = true
        }
        try Task.checkCancellation()
        let next = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
        let allowance = try tone.watchdog(decodedSeconds: next.duration)
        try Task.checkCancellation()
        let (results, signal) = AsyncStream<Bool>.makeStream()
        let delegate = PlaybackDelegate(signal)
        next.delegate = delegate
        try Task.checkCancellation()
        guard next.play() else { throw PlaybackError.couldNotStart }
        player = next

        defer { withExtendedLifetime(delegate) { next.delegate = nil } }
        try await Self.awaitCompletion(results, signal: signal, deadline: ContinuousClock.now + allowance)
    }

    // A timer can only invalidate playback. Only a successful callback
    // from this player's delegate before the deadline may open an answer.
    static func awaitCompletion(
        _ results: AsyncStream<Bool>, signal: AsyncStream<Bool>.Continuation,
        deadline: ContinuousClock.Instant
    ) async throws {
        let watchdog = Task {
            do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
            signal.finish()
        }
        defer { watchdog.cancel() }
        for await success in results {
            if success && !Task.isCancelled && ContinuousClock.now < deadline { return }
            break
        }
        throw PlaybackError.incomplete
    }

    enum PlaybackError: Error { case couldNotStart, incomplete }

    func stop(fade: Bool) async {
        if let player, player.isPlaying, fade {
            player.setVolume(0, fadeDuration: 0.02)
            await Task { try? await Task.sleep(for: .milliseconds(35)) }.value
        }
        player?.stop()
        player = nil
    }

    func releaseSession() {
        guard active else { return }
        try? AVAudioSession.sharedInstance().setActive(false)
        active = false
    }
}

@MainActor
@Observable
final class TonePlayer {
    enum Audition { case idle, playing, failed }
    private(set) var audition = Audition.idle
    private(set) var isPlaying = false
    private(set) var failed = false
    private let output: any ToneSink
    @ObservationIgnored private var scheduleID: UUID?

    // Keep the route observers alive between pairs, even when output is idle.
    @ObservationIgnored private var block: (id: UUID, invalidated: @MainActor () -> Void)?

    func beginBlock(_ id: UUID, invalidated: @escaping @MainActor () -> Void) -> Bool {
        guard block == nil, monitorLease == nil, !isPlaying else { return false }
        block = (id, invalidated)
        if observers.isEmpty { observeAudioChanges() }
        return true
    }

    func endBlock(_ id: UUID) {
        guard block?.id == id else { return }
        block = nil
        if scheduleID != nil { stop() }
        else if operation == nil { removeObservers() }
    }

    private func removeObservers() {
        observers.forEach(center.removeObserver)
        observers.removeAll()
    }

    private let center: NotificationCenter

    init(output: any ToneSink = ToneOutput(), center: NotificationCenter = .default) {
        self.center = center
        self.output = output
    }

    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    @ObservationIgnored private var monitorLease: UUID?

    func reserveForMonitor(_ token: UUID) async -> Bool {
        guard monitorLease == nil else { return false }
        stop()
        monitorLease = token
        await operation?.value
        return monitorLease == token
    }

    func ownsMonitor(_ token: UUID) -> Bool { monitorLease == token }

    func releaseMonitor(_ token: UUID) {
        if monitorLease == token { monitorLease = nil }
    }

    /// Unlike the control state this excludes a pending activation or replacement.
    var rendering: Bool { get async { await output.rendering } }

    func play(frequency: Double, volume: Double) {
        let tone = ReferenceTone(frequency: frequency, volume: volume)
        replace(with: tone.map(ToneRequest.reference))
        if tone == nil { failed = true }
    }

    func auditionA4(volume: Double) {
        guard !isPlaying else { return }
        guard monitorLease == nil, let tone = ReferenceTone.settingsA4(volume: volume) else {
            audition = .failed
            return
        }
        replace(with: .reference(tone))
        audition = .playing
    }

    func stopAudition() {
        // A late Settings disappearance must not cancel a new exercise.
        if audition == .playing { stop() }
        else { audition = .idle }
    }

    func playPair(
        firstHz: Double, secondHz: Double, volume: Double,
        completion: @escaping @MainActor (Bool) -> Void
    ) {
        let tone = ReferenceTone(firstHz: firstHz, secondHz: secondHz, volume: volume)
        replace(with: tone.map(ToneRequest.reference), completion: completion)
        if tone == nil { failed = true }
    }

    /// Each play or replay has a distinct owner. A disappearing view can
    /// relinquish its own request without cancelling another exercise.
    @discardableResult
    func playSchedule(
        _ plan: ToneSchedule, inBlock owner: UUID? = nil, completion: @escaping @MainActor (Bool) -> Void
    ) -> UUID {
        let id = UUID()
        replace(with: .schedule(plan), schedule: id, owner: owner, completion: completion)
        return id
    }

    func stopSchedule(ownedBy id: UUID) {
        if scheduleID == id { stop() }
    }

    func invalidateSchedule() {
        if scheduleID != nil || block != nil { stop() }
    }

    func stop() {
        replace(with: nil)
    }

    private func replace(
        with tone: ToneRequest?, schedule: UUID? = nil, owner: UUID? = nil, interrupted: Bool = false,
        completion: (@MainActor (Bool) -> Void)? = nil
    ) {
        if let owner {
            guard owner == block?.id, !isPlaying else {
                completion?(false)
                return
            }
        } else if let displaced = block {
            block = nil
            displaced.invalidated()
        }
        if monitorLease != nil {
            guard tone != nil else { return }
            failed = true
            completion?(false)
            return
        }
        scheduleID = schedule
        audition = .idle
        isPlaying = tone != nil
        failed = false
        let previous = operation
        previous?.cancel()
        if tone != nil && observers.isEmpty { observeAudioChanges() }

        // Each successor owns cleanup of its predecessor. Waiting also covers
        // a session activation still in flight when Stop or another tap arrives.
        operation = Task {
            // Settle even a request replaced before its activation started.
            var callback = completion
            defer { callback?(false) }
            await previous?.value
            // A route change invalidates the session even when an immediate
            // replay cancels this operation. Always reset before its successor.
            if interrupted {
                await output.stop(fade: false)
                await output.releaseSession()
            } else {
                guard !Task.isCancelled else { return }
                await output.stop(fade: true)
            }
            guard !Task.isCancelled else { return }
            if let tone {
                do {
                    try await output.play(tone)
                    guard !Task.isCancelled else { return }
                    // Start response timing at playback completion, before session teardown.
                    scheduleID = nil
                    isPlaying = false
                    audition = .idle
                    callback?(true)
                    callback = nil
                } catch {
                    guard !Task.isCancelled else { return }
                    if audition == .playing { audition = .failed }
                    else { failed = true }
                }
                guard !Task.isCancelled else { return }
                await output.stop(fade: false)
            }
            guard !Task.isCancelled else { return }
            await output.releaseSession()
            guard !Task.isCancelled else { return }
            if block == nil { removeObservers() }
            isPlaying = false
            scheduleID = nil
            operation = nil
        }
    }

    private func observeAudioChanges() {
        let names = [
            AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
            AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification
        ]
        observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] event in
                if name == AVAudioSession.routeChangeNotification,
                   let raw = event.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   AVAudioSession.RouteChangeReason(rawValue: raw) == .categoryChange { return }
                if name == AVAudioSession.interruptionNotification,
                   let raw = event.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   AVAudioSession.InterruptionType(rawValue: raw) == .ended { return }
                MainActor.assumeIsolated { self?.replace(with: nil, interrupted: true) }
            }
        }
    }
}
