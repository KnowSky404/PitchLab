import Foundation
import PitchLabCore

/// A transient projection of the selected native v1 summaries. Matching keys
/// stay inside the reduction. No identifiers, descriptions or targets leave it.
struct VocalPerformance {
    struct Count {
        private(set) var successes = 0
        private(set) var measurable = 0

        mutating func include(_ result: VocalSummary.Outcome) {
            guard result != .unmeasurable else { return }
            measurable += 1
            if result == .success { successes += 1 }
        }
    }

    struct Pair {
        let tolerance: Int
        let holdMs: Int
        let latest: Date
        var guided = Count()
        var unassisted = Count()
    }

    struct Trend {
        let mode: VocalSummary.Mode
        let motion: VocalControl.Motion?
        let tolerance: Int?
        let holdMs: Int?
        let replayed: Bool
        let sessions: Int
        let points: [VocalComparison.Point]
    }

    enum Gap { case empty, missingEvidence, noMatching, onePolicy, noEligibleTrials, differentConditions }

    let selected: Int
    let missingSetup: Int
    let missingConditions: Int
    let mixedRates: Int
    let trends: [Trend]
    let pairs: [Pair]
    let gap: Gap?

    // The native v1 protocol fixes the detector and scoring rules. Setup
    // v1 stores one input rate per response, unlike Web's session-wide rate.
    private struct Settings: Equatable {
        let source: VocalSetupEvidence.Source
        let targets: [Double]
        let low, high: Double?
        let volume, rate: Double
        let conditions: VocalConditions
        let tolerance, holdMs: Int?
    }

    private struct SeriesKey: Equatable {
        let settings: Settings
        let mode: VocalSummary.Mode
        let motion: String?
        let replayed: [Bool]
    }

    // Only called with the verified, filtered, newest-first local file.
    fileprivate init(rows: [VocalSummary]) {
        var series: [(key: SeriesKey, rows: [VocalSummary])] = []
        var matches: [(settings: Settings, hz: Double, counts: Pair)] = []
        var setupMissing = 0, environmentMissing = 0, rateChanges = 0
        var guided = false, unassisted = false
        for row in rows {
            guard let setup = row.setupEvidence else { setupMissing += 1; continue }
            guard let conditions = row.localConditions, conditions.complete else {
                environmentMissing += 1
                continue
            }
            guard let rate = setup.inputRates.first, setup.inputRates.allSatisfy({ $0 == rate }) else {
                rateChanges += 1
                continue
            }
            let settings = Settings(source: setup.source, targets: setup.targets, low: setup.lowHz, high: setup.highHz,
                                    volume: setup.appVolume, rate: rate, conditions: conditions,
                                    tolerance: row.tolerance, holdMs: row.holdMs)
            let key = SeriesKey(settings: settings, mode: row.mode, motion: row.motion,
                                replayed: row.trials.map(\.replayed))
            if let index = series.firstIndex(where: { $0.key == key }) {
                series[index].rows.append(row)
            } else {
                series.append((key, [row]))
            }
            // Trends group by protocol. Pairs additionally match the actual
            // draw, then tally each policy independently over the full scope.
            guard row.mode == .guided || row.mode == .unassisted,
                  let tolerance = row.tolerance, let hold = row.holdMs else { continue }
            if row.mode == .guided { guided = true } else { unassisted = true }
            for trial in row.trials {
                guard !trial.replayed, trial.outcome != .unmeasurable, let hz = trial.targetHz else { continue }
                let index = matches.firstIndex { $0.hz == hz && $0.settings == settings } ?? matches.count
                if index == matches.count {
                    matches.append((settings, hz, Pair(tolerance: tolerance, holdMs: hold, latest: row.date)))
                }
                if row.mode == .guided {
                    matches[index].counts.guided.include(trial.outcome)
                } else {
                    matches[index].counts.unassisted.include(trial.outcome)
                }
            }
        }
        selected = rows.count
        missingSetup = setupMissing
        missingConditions = environmentMissing
        mixedRates = rateChanges
        trends = series.map { group in
            let key = group.key
            return Trend(mode: key.mode, motion: key.motion.flatMap(VocalControl.Motion.init(rawValue:)),
                         tolerance: key.settings.tolerance, holdMs: key.settings.holdMs,
                         replayed: key.replayed.contains(true), sessions: group.rows.count,
                         points: group.rows.prefix(5).reversed().map {
                             VocalComparison.Point($0, indicators: $0.retainedIndicators)
                         })
        }
        pairs = matches.map(\.counts).filter { $0.guided.measurable > 0 && $0.unassisted.measurable > 0 }
        if !pairs.isEmpty { gap = nil }
        else if rows.isEmpty { gap = .empty }
        else if series.isEmpty { gap = .missingEvidence }
        else if series.allSatisfy({ $0.key.mode == .control }) { gap = .noMatching }
        else if !guided || !unassisted { gap = .onePolicy }
        else if !matches.contains(where: { $0.counts.guided.measurable > 0 }) ||
                    !matches.contains(where: { $0.counts.unassisted.measurable > 0 }) { gap = .noEligibleTrials }
        else { gap = .differentConditions }
    }
}

extension VocalHistory {
    func performance(selection: VocalSelection, calendar: Calendar, revision expected: UUID) throws -> VocalPerformance {
        guard revision == expected, !selection.dates.isInvalid(in: calendar) else { throw ManualError.conflict }
        let rows = try verifiedRows()
        try requireKnownFields()
        return VocalPerformance(rows: selection.rows(rows, calendar: calendar))
    }
}

/// Home never retains the full report or matched feedback pairs.
struct VocalOverview {
    let groups: [VocalPerformance.Trend]
    let missingSetup, missingConditions, mixedRates: Int

    @MainActor init(history: VocalHistory, revision: UUID) throws {
        let data = try history.performance(selection: .init(), calendar: .current, revision: revision)
        groups = Array(data.trends.prefix(3))
        missingSetup = data.missingSetup
        missingConditions = data.missingConditions
        mixedRates = data.mixedRates
    }
}
