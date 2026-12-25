import Foundation
import PitchLabCore

/// Saved, completed sessions only. The native v1 file has completion dates,
/// not start dates. Nothing here can reach a sync or Direction store.
struct VocalSelection: Equatable {
    enum Module { case control, matching }
    enum Mode: String { case practice, assessment }
    enum Measurability { case all, partial, unmeasurable }
    var module: Module?
    var mode: Mode?
    var measurability: Measurability?
    var motion: VocalControl.Motion?
    var feedback: VocalRound.Feedback?
    var tolerance: VocalMatching.Tolerance?
    var hold: VocalMatching.Hold?
    var from: Date?
    var through: Date?

    var dates: HistorySelection { HistorySelection(from: from, through: through) }

    func rows(_ summaries: [VocalSummary], calendar: Calendar) -> [VocalSummary] {
        let range = dates
        guard !range.isInvalid(in: calendar) else { return [] }
        return summaries.filter { item in
            guard range.includesDay(item.date, in: calendar) else { return false }
            if let module, (item.mode == .control) != (module == .control) { return false }
            if let mode, mode != item.reportMode { return false }
            if let measurability, measurability != item.measurability { return false }
            if let motion, motion.rawValue != item.motion { return false }
            if let feedback, feedback != item.feedback { return false }
            if let tolerance, tolerance.rawValue != item.tolerance { return false }
            if let hold, hold.rawValue != item.holdMs { return false }
            return true
        }.sorted {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date > $1.date
        }
    }
}

extension VocalSummary {
    // Web groups by training mode independently of exercise and feedback.
    var reportMode: VocalSelection.Mode {
        switch mode {
        case .control, .guided, .delayed: .practice
        case .unassisted: .assessment
        }
    }

    var feedback: VocalRound.Feedback {
        switch mode {
        case .guided, .control: .guided
        case .delayed: .delayed
        case .unassisted: .unassisted
        }
    }

    var successful: Int { trials.count { $0.outcome == .success } }
    var measurable: Int { trials.count { $0.outcome != .unmeasurable } }
    // Select whole sessions. A failed, measurable trial still contributes to the denominator.
    var measurability: VocalSelection.Measurability {
        let count = measurable
        if count == 0 { return .unmeasurable }
        return count == trials.count ? .all : .partial
    }

    var successRate: Double? { measurable == 0 ? nil : Double(successful) / Double(measurable) }
}

/// A privacy allowlist, independent of the storage model. Session numbers
/// link the two CSV tables only for the same selection and snapshot.
struct VocalReport: Encodable {
    enum Format: String, CaseIterable { case sessions, trials, json, markdown }
    enum Failure: Error { case invalidSelection }
    let format = "pitchlab-apple-vocal-report"
    let version = 1
    let scope = "saved-device-summaries"
    let sessions: [Session]

    struct Session: Encodable {
        let number: Int
        let completedAtUTC, module, mode, feedback: String
        let motion: String?
        let toleranceCents, requiredHoldMs: Int?
        let successful, measurable: Int
        let successRate: Double?
        let trials: [Trial]

        init(_ item: VocalSummary, number: Int) {
            self.number = number
            completedAtUTC = item.date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
            module = item.mode == .control ? "control" : "matching"
            mode = item.reportMode.rawValue
            feedback = item.mode == .control ? "guided" : item.mode.rawValue
            motion = item.motion
            toleranceCents = item.tolerance
            requiredHoldMs = item.holdMs
            successful = item.successful
            measurable = item.measurable
            successRate = item.successRate
            trials = item.trials.enumerated().map { Trial($0.element, number: $0.offset + 1) }
        }
    }

    struct Trial: Encodable {
        let number: Int
        let outcome: String
        let coverage: Double
        let targetHz: Double?
        let replayed: Bool?
        let changeCents, turnCents, consistency, sdCents: Double?
        let finalCents, meanAbsoluteCents, longestMs: Double?

        init(_ item: VocalSummary.Trial, number: Int) {
            self.number = number
            outcome = item.outcome.rawValue
            coverage = item.coverage
            targetHz = item.targetHz
            replayed = item.targetHz == nil ? nil : item.replayed
            changeCents = item.changeCents
            turnCents = item.turnCents
            consistency = item.consistency
            sdCents = item.sdCents
            finalCents = item.finalCents
            meanAbsoluteCents = item.meanAbsoluteCents
            longestMs = item.longestMs
        }
    }

    init(_ items: [VocalSummary]) throws {
        guard (1...50).contains(items.count), Set(items.map(\.id)).count == items.count,
              items.allSatisfy(\.valid) else { throw Failure.invalidSelection }
        sessions = items.enumerated().map { Session($0.element, number: $0.offset + 1) }
    }

    func data(_ format: Format) throws -> Data {
        switch format {
        case .json:
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            return try encoder.encode(self)
        case .markdown: return Data(markdown.utf8)
        case .sessions, .trials: return Data(csv(trials: format == .trials).utf8)
        }
    }

    private func csv(trials: Bool) -> String {
        // All text columns are closed enums or generated ISO timestamps.
        // Preserve signed measurements as numeric cells.
        func number<T: Numeric>(_ value: T?) -> String { value.map { String(describing: $0) } ?? "" }
        let common = "session,completed_at_utc,module,mode,feedback,motion,tolerance_cents,required_hold_ms,"
        let columns = trials
            ? "trial,outcome,coverage,target_hz,replayed,change_cents,turn_cents,consistency,sd_cents,final_cents,mae_cents,longest_ms"
            : "trials,successful,measurable,success_rate"
        var rows = [common + columns]
        func append(_ fields: [String]) {
            rows.append(fields.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }.joined(separator: ","))
        }
        for s in sessions {
            let values = [String(s.number), s.completedAtUTC, s.module, s.mode, s.feedback,
                          s.motion ?? "", number(s.toleranceCents), number(s.requiredHoldMs)]
            if trials {
                for t in s.trials {
                    append(values + [
                        String(t.number), t.outcome, number(t.coverage), number(t.targetHz),
                        t.replayed.map { String($0) } ?? "", number(t.changeCents), number(t.turnCents),
                        number(t.consistency), number(t.sdCents), number(t.finalCents),
                        number(t.meanAbsoluteCents), number(t.longestMs)
                    ])
                }
            } else {
                append(values + [String(s.trials.count), String(s.successful), String(s.measurable), number(s.successRate)])
            }
        }
        return rows.joined(separator: "\r\n") + "\r\n"
    }

    private var markdown: String {
        var lines = ["# PitchLab vocal summaries", "",
                     "Saved sessions only. Capture conditions and volume are unavailable. No cross-session comparisons.",
                     "Distributions show minimum / upper median / maximum. Missing errors are excluded."]
        func distribution(_ values: [Double]) -> String {
            let sorted = values.sorted()
            guard let first = sorted.first, let last = sorted.last else { return "— (n=0)" }
            return [first, sorted[sorted.count / 2], last].map {
                String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), $0)
            }.joined(separator: " / ") + " (n=\(sorted.count))"
        }
        for s in sessions {
            lines += ["", "## \(s.number). \(s.completedAtUTC) · \(s.module) · \(s.mode) · \(s.feedback)", ""]
            if let motion = s.motion { lines.append("- Motion: \(motion)") }
            if let tolerance = s.toleranceCents, let hold = s.requiredHoldMs {
                lines.append("- Target band: ±\(tolerance) cents, hold \(hold) ms")
            }
            let measured = s.trials.filter { $0.outcome != "unmeasurable" }
            lines.append("- Successful / measurable / total: \(s.successful) / \(s.measurable) / \(s.trials.count)")
            lines.append("- Coverage (%): " + distribution(s.trials.map { $0.coverage * 100 }))
            lines.append("- SD (cents): " + distribution(measured.compactMap(\.sdCents)))
            if s.module == "matching" {
                lines.append("- MAE (cents): " + distribution(measured.compactMap(\.meanAbsoluteCents)))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
