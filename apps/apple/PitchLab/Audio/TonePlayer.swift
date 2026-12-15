import AVFoundation
import Observation

@MainActor
@Observable
final class TonePlayer: NSObject, AVAudioPlayerDelegate {
    private(set) var isPlaying = false
    private(set) var failed = false

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var pending: ReferenceTone?
    @ObservationIgnored private var transition: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    func play(frequency: Double, volume: Double) {
        let tone = ReferenceTone(frequency: frequency, volume: volume)
        failed = tone == nil
        replace(with: tone)
    }

    func stop() {
        failed = false
        replace(with: nil)
    }

    private func replace(with tone: ReferenceTone?) {
        isPlaying = tone != nil
        guard let player else {
            if let tone { start(tone) }
            return
        }

        // Retain only the latest request. The old player must stop before a new one starts.
        pending = tone
        guard transition == nil else { return }
        watchdog?.cancel()
        player.setVolume(0, fadeDuration: 0.02)
        transition = Task {
            do { try await Task.sleep(for: .milliseconds(35)) } catch { return }
            transition = nil
            if let pending {
                self.pending = nil
                player.stop()
                start(pending)
            } else {
                finish(failed: failed)
            }
        }
    }

    private func start(_ tone: ReferenceTone) {
        do {
            if player == nil {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, options: .mixWithOthers)
                observeAudioChanges()
                try session.setActive(true)
            }
            let next = try AVAudioPlayer(data: tone.waveData(), fileTypeHint: AVFileType.wav.rawValue)
            player = next
            next.delegate = self
            guard next.play() else {
                finish(failed: true)
                return
            }
            // A missing delegate callback must not leave controls or the session active.
            watchdog = Task {
                do { try await Task.sleep(for: .seconds(4)) } catch { return }
                finish(failed: true)
            }
        } catch {
            finish(failed: true)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        settle(ObjectIdentifier(player), failed: !flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        settle(ObjectIdentifier(player), failed: true)
    }

    // Older AVFoundation SDKs do not isolate the delegate to the main actor.
    nonisolated private func settle(_ source: ObjectIdentifier, failed: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let player, ObjectIdentifier(player) == source, transition == nil else { return }
            finish(failed: failed)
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
                MainActor.assumeIsolated { self?.finish() }
            }
        }
    }

    private func finish(failed: Bool = false) {
        pending = nil
        transition?.cancel()
        transition = nil
        watchdog?.cancel()
        watchdog = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        player?.stop()
        player = nil
        isPlaying = false
        self.failed = failed
        try? AVAudioSession.sharedInstance().setActive(false)
    }
}
