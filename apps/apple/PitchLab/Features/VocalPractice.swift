import Foundation
import Observation
import PitchLabCore

/// Applies each derived frame once. The renderer and recorder cannot observe
/// the hidden trial scores of an unfinished assessment.
@MainActor @Observable
final class VocalPractice {
    let id = UUID()
    let volume: Double
    let exercise: VocalRound.Exercise
    private(set) var phase = VocalRound.Phase.ready
    private(set) var elapsedMs = 0.0
    private(set) var trial = 1
    private(set) var completed: [VocalRound.Result]?
    private(set) var completedAt: Date?
    private(set) var canReplay = false
    @ObservationIgnored private var round: VocalRound
    @ObservationIgnored private var responseID: UUID?
    @ObservationIgnored private var lastFrame = -1.0

    private(set) var traceOffer = false

    private(set) var checkpointFailed = false
    @ObservationIgnored private var log: VocalAttempts?
    @ObservationIgnored private var marker: VocalAttempt?
    @ObservationIgnored private var opened: ContinuousClock.Instant?

    init(exercise: VocalRound.Exercise, volume: Double, retainDerivedTraces: Bool = false,
         unfinished: VocalAttempts? = nil) {
        log = unfinished
        self.exercise = exercise
        self.volume = volume
        round = VocalRound(exercise, retainDerivedTraces: retainDerivedTraces)
        traceOffer = retainDerivedTraces
    }

    var isMatching: Bool {
        if case .matching = exercise { return true }
        return false
    }

    var displayLive: Bool { phase == .responding && round.displayLive }
    var displayedTarget: Double? { displayLive ? round.displayedTarget : nil }
    var count: Int { round.trialCount }

    // A guided replay replaces the discarded attempt's rate for the same trial.
    @ObservationIgnored private var responseRates: [Int: Double] = [:]

    // Match the Web start marker. Never publish intermediate trial progress.
    func inputOpened() {
        guard let log, opened == nil, phase == .reference || phase == .responding else { return }
        opened = .now
        let entry = VocalAttempt(id: id, started: Int64(Date.now.timeIntervalSince1970),
                                 kind: .init(exercise), status: .incomplete, stage: .opened, finished: 0, elapsed: 0)
        do {
            try log.replace(nil, with: entry)
            marker = entry
        } catch { checkpointFailed = true }
    }

    // Called once after source shutdown. An absent or changed marker never
    // authorizes insertion, even after a replay or a late hardware callback.
    func finishCheckpoint(interrupted: Bool, foreground: Bool) {
        defer { log = nil; marker = nil; opened = nil }
        guard let log, let marker, let opened else { return }
        let stage: VocalAttempt.Stage = switch phase {
        case .reference: .reference
        case .guarding: .guarding
        case .responding: .responding
        default: .unknown
        }
        let final = completed == nil ? VocalAttempt(
            id: id, started: marker.started, kind: marker.kind,
            status: interrupted && foreground ? .invalid : .abandoned, stage: stage,
            finished: trial - 1,
            elapsed: max(VocalAttempt.minimumSeconds(trial - 1), opened.duration(to: .now).components.seconds)
        ) : nil
        do { try log.replace(marker, with: final) }
        catch { checkpointFailed = true }
    }

    func noteInputRate(_ rate: Double) {
        guard phase == .responding, responseID != nil, completed == nil else { return }
        responseRates[trial] = rate
    }

    var completedInputRates: [Double]? {
        guard let completed, !completed.isEmpty else { return nil }
        let rates = (1...completed.count).compactMap { responseRates[$0] }
        guard rates.count == completed.count,
              rates.allSatisfy({ (16_000...96_000).contains($0) }) else { return nil }
        return rates
    }

    private static func draw() -> Double { Double.random(in: 0..<1) }

    func start() -> VocalRound.Effect? {
        do { return publish(try round.start(draw: Self.draw)) }
        catch { return publish(.close) }
    }

    func playbackEnded(_ id: UUID) -> VocalRound.Effect? {
        publish(round.playbackEnded(id, naturally: true))
    }

    func guardElapsed(_ id: UUID) -> VocalRound.Effect? {
        publish(round.guardElapsed(id))
    }

    func replay() -> VocalRound.Effect? { publish(round.replay()) }

    // A final batch may race scene deactivation. Only the live source
    // holding the foreground token can commit a finished round.
    func confirmCompletion() -> Bool {
        guard phase == .finished, completed == nil, let result = round.completed else { return false }
        completed = result
        completedAt = Date()
        return true
    }

    func takeConfirmedTraces() -> [[VocalResponseTrace.Observation]]? {
        guard completed != nil, traceOffer else { return nil }
        traceOffer = false
        return round.takeCompletedTraces()
    }

    func discardTraces() {
        traceOffer = false
        round.discardTraces()
    }

    func cancel() {
        guard completed == nil else { return }
        discardTraces()
        _ = publish(round.cancel())
        phase = .cancelled
    }

    func accept(_ points: [PitchMonitor.Point]) -> VocalRound.Effect? {
        guard let responseID else { return nil }
        for point in points where point.elapsedMilliseconds > lastFrame {
            lastFrame = point.elapsedMilliseconds
            let ms = lastFrame.rounded(.toNearestOrAwayFromZero)
            elapsedMs = min(5_000, ms)
            do {
                if let effect = try round.receive(responseID, elapsedMs: ms,
                                                  hz: point.frequencyHz, draw: Self.draw) {
                    if case .play = effect { trial += 1 }
                    return publish(effect)
                }
            } catch { return publish(.close) }
        }
        return nil
    }

    private func publish(_ effect: VocalRound.Effect?) -> VocalRound.Effect? {
        guard let effect else { return nil }
        responseID = nil
        if case let .listen(id) = effect {
            responseID = id
            responseRates[trial] = nil
        }
        phase = round.phase
        if phase == .cancelled { discardTraces() }
        canReplay = round.canReplay
        elapsedMs = 0
        lastFrame = -1
        return effect
    }
}
