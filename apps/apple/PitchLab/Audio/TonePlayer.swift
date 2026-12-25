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

/// The system can activate a session inside AVAudioPlayer.play() too. Keep all
/// blocking output work, including synthesis, off the UI actor.
private actor ToneOutput {
    private var player: AVAudioPlayer?
    private var active = false
    var rendering: Bool { player?.isPlaying == true }

    func play(_ tone: ReferenceTone) async throws {
        #if DEBUG
        if SilentDirectionPlayback.session != nil {
            try await SilentDirectionPlayback.waitForPair()
            return
        }
        #endif
        if !active {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: .mixWithOthers)
            try session.setActive(true)
            active = true
        }
        try Task.checkCancellation()
        let next = try AVAudioPlayer(data: tone.waveData(), fileTypeHint: AVFileType.wav.rawValue)
        try Task.checkCancellation()
        let (results, signal) = AsyncStream<Bool>.makeStream()
        let delegate = PlaybackDelegate(signal)
        next.delegate = delegate
        guard next.play() else { throw PlaybackError.couldNotStart }
        player = next

        // Interruption or a silently stopped player may deliver no completion at all.
        let watchdog = Task {
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            signal.finish()
        }
        defer {
            watchdog.cancel()
            withExtendedLifetime(delegate) { next.delegate = nil }
        }
        for await success in results {
            if success { return }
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
    private let output = ToneOutput()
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
        replace(with: tone)
        if tone == nil { failed = true }
    }

    func auditionA4(volume: Double) {
        guard !isPlaying else { return }
        guard monitorLease == nil, let tone = ReferenceTone.settingsA4(volume: volume) else {
            audition = .failed
            return
        }
        replace(with: tone)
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
        replace(with: tone, completion: completion)
        if tone == nil { failed = true }
    }

    func stop() {
        replace(with: nil)
    }

    private func replace(
        with tone: ReferenceTone?, interrupted: Bool = false,
        completion: (@MainActor (Bool) -> Void)? = nil
    ) {
        if monitorLease != nil {
            guard tone != nil else { return }
            failed = true
            completion?(false)
            return
        }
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
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            isPlaying = false
            operation = nil
        }
    }

    private func observeAudioChanges() {
        let names = [
            AVAudioSession.interruptionNotification, AVAudioSession.routeChangeNotification,
            AVAudioSession.mediaServicesWereLostNotification, AVAudioSession.mediaServicesWereResetNotification
        ]
        observers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] event in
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
