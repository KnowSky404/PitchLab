import Foundation
import PitchLabCore

/// Optional per-round evidence. A missing value means the setup is unknown.
struct VocalSetupEvidence: Equatable, Codable {
    enum Source: String, Codable { case control, fixed, anchor, list, region }

    let version: Int
    let source: Source
    let targets: [Double]
    let lowHz: Double?
    let highHz: Double?
    let appVolume: Double
    let inputRates: [Double]

    @MainActor
    init?(completed session: VocalPractice) {
        guard session.completed != nil, let rates = session.completedInputRates else { return nil }
        version = 1
        appVolume = session.volume
        inputRates = rates
        switch session.exercise {
        case .control:
            source = .control
            targets = []
            lowHz = nil
            highHz = nil
        case let .matching(draw, _, _, _):
            switch draw {
            case let .fixed(hz):
                source = .fixed
                targets = [hz]
                lowHz = nil
                highHz = nil
            case let .anchor(hz):
                source = .anchor
                targets = [hz]
                lowHz = nil
                highHz = nil
            case let .list(values, low, high):
                source = .list
                targets = values
                lowHz = low
                highHz = high
            case let .region(low, high):
                source = .region
                targets = []
                lowHz = low
                highHz = high
            }
        }
    }

    func fits(_ item: VocalSummary) -> Bool {
        guard version == 1, (0.01...1).contains(appVolume),
              inputRates.count == item.trials.count,
              inputRates.allSatisfy({ (16_000...96_000).contains($0) }),
              (source == .control) == (item.mode == .control) else { return false }
        let actual = item.trials.compactMap(\.targetHz)
        if source != .control, actual.count != item.trials.count { return false }
        switch source {
        case .control:
            return targets.isEmpty && actual.isEmpty && lowHz == nil && highHz == nil
        case .fixed, .anchor:
            return lowHz == nil && highHz == nil && targets.count == 1 &&
                (65...1_000).contains(targets[0]) && actual.allSatisfy { $0 == targets[0] }
        case .list, .region:
            guard let lowHz, let highHz, lowHz >= 65, highHz <= 1_000, lowHz <= highHz,
                  actual.allSatisfy({ (lowHz...highHz).contains($0) }) else { return false }
            if source == .region { return targets.isEmpty }
            return (1...32).contains(targets.count) && targets.allSatisfy { (lowHz...highHz).contains($0) }
                && actual.allSatisfy { targets.contains($0) }
        }
    }
}
