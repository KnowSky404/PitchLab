import AVFoundation
import Observation

/// The system can activate a session inside AVAudioPlayer.play() too. Keep all
/// blocking output work, including synthesis, off the UI actor.
private actor ToneOutput {
    private var player: AVAudioPlayer?
    private var active = false
    var rendering: Bool { player?.isPlaying == true }

    func start(_ tone: ReferenceTone) throws {
        if !active {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, options: .mixWithOthers)
            try session.setActive(true)
            active = true
        }
        try Task.checkCancellation()
        let next = try AVAudioPlayer(data: tone.waveData(), fileTypeHint: AVFileType.wav.rawValue)
        try Task.checkCancellation()
        guard next.play() else { throw PlaybackError.couldNotStart }
        player = next
    }

    enum PlaybackError: Error { case couldNotStart, timeout }

    func waitForEnd() async throws {
        // The finite PCM buffer determines duration. Poll only to settle the UI.
        let deadline = ContinuousClock.now + .seconds(4)
        while player?.isPlaying == true {
            if ContinuousClock.now >= deadline { throw PlaybackError.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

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
    private(set) var isPlaying = false
    private(set) var failed = false
    private let output = ToneOutput()
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    /// Unlike the control state this excludes a pending activation or replacement.
    var rendering: Bool { get async { await output.rendering } }

    func play(frequency: Double, volume: Double) {
        let tone = ReferenceTone(frequency: frequency, volume: volume)
        replace(with: tone)
        failed = tone == nil
    }

    func stop() {
        replace(with: nil)
    }

    private func replace(with tone: ReferenceTone?, interrupted: Bool = false) {
        isPlaying = tone != nil
        failed = false
        let previous = operation
        previous?.cancel()
        if tone != nil && observers.isEmpty { observeAudioChanges() }

        // Each successor owns cleanup of its predecessor. Waiting also covers
        // a session activation still in flight when Stop or another tap arrives.
        operation = Task {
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
                    try await output.start(tone)
                    try await output.waitForEnd()
                } catch {
                    guard !Task.isCancelled else { return }
                    failed = true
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
