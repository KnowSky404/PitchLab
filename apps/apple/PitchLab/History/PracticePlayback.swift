import Foundation
import PitchLabCore

/// Ephemeral evidence for exactly one round. A fresh instance owns its history ID.
struct PracticePlayback {
    let id = UUID()
    private var volume: Double?
    private var observed: [Int: (pair: DirectionRound.Pair, replays: Int)] = [:]
    private var inconsistent = false

    init() {}

    /// Called with the exact input sent to playPair, including interrupted attempts and replays.
    mutating func observe(_ round: DirectionRound, volume: Double) {
        guard round.mode == .practice, !inconsistent else { return }
        let prior = observed[round.index]
        guard round.phase == .playing, (0.01...1).contains(volume),
              self.volume == nil || self.volume == volume,
              round.replayCount == (prior?.replays ?? -1) + 1,
              prior == nil || prior?.pair == round.current else {
            inconsistent = true
            return
        }
        self.volume = volume
        observed[round.index] = (round.current, round.replayCount)
    }

    func conditions(for round: DirectionRound, id: UUID) -> PracticeConditions? {
        guard id == self.id, !inconsistent, let volume,
              round.minHz == 110, round.maxHz == 880,
              let trials = round.completedPracticeTrials, trials.count == 10,
              trials.allSatisfy({ trial in
                  let attempt = observed[trial.id]
                  return attempt?.pair == trial.pair && attempt?.replays == trial.feedback.replayCount
              }) else { return nil }
        return PracticeConditions(volume: volume)
    }
}

/// Versioned native playback contract. The parent summary supplies mode and interval.
/// Bump the profile if any fixed generation, presentation or synthesis rule changes.
struct PracticeConditions: Codable, Equatable {
    private static let current = "apple-pitch-direction-practice-v1"
    private let profile: String
    let volume: Double
    let gain: Double

    init(volume: Double) {
        profile = Self.current
        self.volume = volume
        gain = 0.16 * volume
    }

    private struct Field: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    init(from decoder: Decoder) throws {
        let keys = try decoder.container(keyedBy: Field.self)
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        profile = try fields.decode(String.self, forKey: .profile)
        volume = try fields.decode(Double.self, forKey: .volume)
        gain = try fields.decode(Double.self, forKey: .gain)
        guard keys.allKeys.count == 3, profile == Self.current,
              (0.01...1).contains(volume), gain == 0.16 * volume else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: decoder.codingPath, debugDescription: "Unknown or inconsistent practice conditions"
            ))
        }
    }
}
