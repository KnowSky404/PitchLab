import Foundation
import Observation
import PitchLabCore

protocol ListeningRun: Sendable {
    associatedtype Answer
    var phase: ListeningPhase { get }
    var playingPair: ListeningPair? { get }
    var unanswered: Int? { get }
    var canReplay: Bool { get }
    mutating func more() throws
    mutating func ended() throws
    mutating func answer(_ choice: Answer) throws
}

extension AdaptivePractice: ListeningRun {
    var playingPair: ListeningPair? { phase == .playing ? pair : nil }
    var unanswered: Int? { nil } // No fixed denominator.
    var canReplay: Bool { false }
    mutating func more() throws { try next() }
}

extension GuidedNotes: ListeningRun {
    var unanswered: Int? { count - answered }
}

extension ToneSchedule {
    static func listening(first: Double, second: Double? = nil, volume: Int) throws -> ToneSchedule {
        func tone(_ onset: Double, _ hz: Double) -> Event {
            Event(onsetMs: onset, durationMs: 400, attackMs: 12, releaseMs: 25, frequencyHz: hz, peakGain: 0.12)
        }
        var events = [tone(0, first)]
        if let second { events.append(tone(600, second)) }
        return try ToneSchedule(events, volume: volume)
    }
}

/// Each screen owns its own in-memory run. The audio lease covers every
/// between-question pause. Completion releases audio but keeps no durable result.
@MainActor @Observable
final class ListeningSession<Run: ListeningRun> {
    enum Action {
        case start(() throws -> Run), preview(() throws -> Note), configure(() -> Void)
        case more, answer(Run.Answer), stop, reset
    }

    private(set) var run: Run?
    private(set) var preview: Note?
    private(set) var revision = UUID()
    private(set) var stopped = false
    private(set) var failed = false
    private(set) var missing: Int?
    private(set) var percent: Int?
    private weak var player: TonePlayer?
    private var owner: UUID?
    private var volume: Double?

    func update(player: TonePlayer, active: Bool, volume: Double) {
        guard self.player !== player || !active || self.volume != volume else { return }
        if run != nil || preview != nil { interrupt() }
        // The app may revoke the audio lease before the screen observes
        // inactivity or a level change. Keep omissions but clear the old error.
        failed = false
        revision = UUID()
        self.player = player
        self.volume = active ? volume : nil
        percent = nil
        let scaled = volume * 100
        if active, (0.01...1).contains(volume), abs(scaled - scaled.rounded()) < 1e-9 {
            percent = Int(scaled.rounded())
        }
    }

    func leave() {
        clear()
        player = nil
        volume = nil
        percent = nil
    }

    private func release() {
        if let id = owner {
            owner = nil
            player?.endBlock(id)
        }
    }

    private func clear() {
        revision = UUID()
        release()
        run = nil
        preview = nil
        failed = false
        stopped = false
        missing = nil
    }

    private func interrupt(error: Bool = false) {
        let active = run != nil && run?.phase != .done
        let remaining = run?.unanswered
        clear()
        stopped = active
        missing = active ? remaining : nil
        failed = error
    }

    func send(_ action: Action, from ticket: UUID) {
        guard revision == ticket, let player, volume != nil else { return }
        do {
            switch action {
            case .configure(let edit):
                guard run == nil, owner == nil else { return }
                revision = UUID()
                edit()
                return
            case .preview, .start:
                guard owner == nil, run == nil, percent != nil else { return }
                clear()
                let id = UUID()
                guard player.beginBlock(id, invalidated: { [weak self] in
                    guard let self, self.owner == id else { return }
                    self.interrupt(error: true)
                }) else { failed = true; return }
                owner = id
                if case .start(let make) = action { run = try make() }
                if case .preview(let make) = action { preview = try make() }
            case .more:
                guard owner != nil, var current = run, current.phase == .next || current.canReplay else { return }
                try current.more()
                run = current
            case .answer(let choice):
                guard owner != nil, var current = run, current.phase == .ready else { return }
                try current.answer(choice)
                revision = UUID()
                run = current
                if current.phase == .done { release() }
                return
            case .stop:
                if owner != nil { interrupt() }
                return
            case .reset:
                if run?.phase == .done { clear() }
                return
            }

            let pair = run?.playingPair
            guard let id = owner, let percent, let first = pair?.firstHz ?? preview?.frequency
            else { throw ListeningError.transition }
            let plan = try ToneSchedule.listening(first: first, second: pair?.secondHz, volume: percent)
            let pending = UUID()
            revision = pending
            player.playSchedule(plan, inBlock: id) { [weak self] success in
                guard let self, self.owner == id, self.revision == pending else { return }
                guard success else { self.interrupt(error: true); return }
                if self.preview != nil { self.clear(); return }
                do {
                    try self.run?.ended()
                    self.revision = UUID()
                } catch { self.interrupt(error: true) }
            }
        } catch { interrupt(error: true) }
    }
}
