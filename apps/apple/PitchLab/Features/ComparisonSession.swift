import Foundation
import Observation
import PitchLabCore

extension ComparisonRound.Pair {
    func schedule(volume: Int) throws -> ToneSchedule {
        try ToneSchedule([
            .init(onsetMs: 0, durationMs: 400, attackMs: 12, releaseMs: 25, frequencyHz: firstHz, peakGain: firstPeak),
            .init(onsetMs: 600, durationMs: 400, attackMs: 12, releaseMs: 25, frequencyHz: secondHz, peakGain: secondPeak)
        ], volume: volume)
    }
}

/// Owns one visible comparison. A block outlives each individual playback.
/// Every control and completion must match the transition that produced it.
@MainActor @Observable
final class ComparisonSession {
    enum Action {
        case setup(ComparisonRound.Exercise, ComparisonRound.Mode), start
        case demo(ComparisonRound.Example)
        case more, answer(ComparisonRound.Choice), stop, reset
    }

    private(set) var exercise = ComparisonRound.Exercise.pitch(.one)
    private(set) var difference = ComparisonRound.Difference.one
    private(set) var mode = ComparisonRound.Mode.practice
    private(set) var round: ComparisonRound?
    private(set) var example: ComparisonRound.Example?
    private(set) var revision = UUID()
    private(set) var missing: Int?
    private(set) var failed = false
    private(set) var percent: Int?
    private(set) var snapshot: ComparisonRecord?
    private var start: (wall: Date, ms: Double)?
    private var owner: UUID?
    private weak var player: TonePlayer?
    private var level: Double?
    private let origin = ContinuousClock.now

    private var now: Double {
        let delta = origin.duration(to: .now).components
        return Double(delta.seconds) * 1000 + Double(delta.attoseconds) / 1e15
    }

    func update(player: TonePlayer, active: Bool, volume: Double) {
        if self.player !== player || level != volume || !active {
            if owner != nil { interrupt() }
            revision = UUID()
        }
        self.player = player
        level = active ? volume : nil
        percent = nil
        guard active, (0.01...1).contains(volume) else { return }
        let scaled = volume * 100
        // The native slider steps by 0.01. Do not silently coerce a custom level.
        if abs(scaled - scaled.rounded()) < 1e-9 { percent = Int(scaled.rounded()) }
    }

    func leave() {
        clear()
        player = nil
        level = nil
        percent = nil
    }

    private func clear() {
        revision = UUID()
        let previous = owner
        owner = nil
        start = nil
        snapshot = nil
        round = nil
        example = nil
        missing = nil
        failed = false
        if let previous { player?.endBlock(previous) }
    }

    private func interrupt(error: Bool = false) {
        let unanswered = round.map { $0.count - $0.answered }
        clear()
        missing = unanswered
        failed = error
    }

    func send(_ action: Action, from token: UUID) {
        guard token == revision, let player, level != nil else { return }
        do {
            switch action {
            case .setup(let selection, let conduct):
                guard owner == nil, round == nil else { return }
                revision = UUID()
                if case .pitch(let step) = selection { difference = step }
                exercise = selection
                mode = conduct
                return
            case .start, .demo:
                guard owner == nil, round == nil, let percent else { return }
                clear()
                let id = UUID()
                guard player.beginBlock(id, invalidated: { [weak self] in
                    guard let self, self.owner == id else { return }
                    self.interrupt(error: true)
                }) else {
                    failed = true
                    return
                }
                owner = id
                if case .start = action {
                    start = (.now, now)
                    round = try ComparisonRound(exercise: exercise, mode: mode, volume: percent)
                } else if case .demo(let demo) = action {
                    example = demo
                }
            case .more:
                guard var current = round, current.canReplay || current.phase == .next else { return }
                try current.more()
                round = current
            case .answer(let choice):
                guard owner != nil, var current = round, current.phase == .answer else { return }
                let answeredAt = now
                try current.answer(choice, at: answeredAt)
                revision = UUID()
                round = current
                if current.phase == .done, let id = owner {
                    // Freeze once. A missing writer or invalid clock disables saving only.
                    if let start, let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                        snapshot = try? ComparisonRecord.completed(
                            current, id: UUID(), version: version, rate: ToneWave.rate,
                            start: start.wall, end: .now, elapsed: answeredAt - start.ms
                        )
                    }
                    start = nil
                    owner = nil
                    player.endBlock(id)
                }
                return
            case .stop:
                if owner != nil { interrupt() }
                return
            case .reset:
                if round?.phase == .done { clear() }
                return
            }

            guard let id = owner, let pair = round?.playingPair ?? example?.pair,
                  let volume = round?.volume ?? percent else { throw ComparisonRound.Invalid.transition }
            let plan = try pair.schedule(volume: volume)
            let pending = UUID()
            revision = pending
            player.playSchedule(plan, inBlock: id) { [weak self] success in
                guard let self, self.owner == id, self.revision == pending else { return }
                guard success else { self.interrupt(error: true); return }
                if self.example != nil { self.clear(); return }
                do {
                    let end = self.now
                    try self.round?.ended(at: end)
                    self.revision = UUID()
                } catch { self.interrupt(error: true) }
            }
        } catch { interrupt(error: true) }
    }
}
