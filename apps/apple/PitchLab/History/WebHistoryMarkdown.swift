import Foundation

/// Read only the already revalidated Web sessions chosen for this export.
/// Keep raw, canonical fragments for protocol grouping and the indented JSON details.
struct WebHistoryMarkdown {
    private struct Session: Decodable {
        let startedAt, module: String
        let volume: Int
        let `protocol`: Spec
        let trials: [Trial]
        let summary: Summary

        struct Spec: Decodable {
            let protocolId, mode, feedback: String
            let protocolVersion: Int
            let difficulty: Int?
            let minHz, maxHz: Double?
            let config: Config?
        }
        struct Config: Decodable {
            let motion: String?
            let tolerance, holdMs: Int?
        }
        struct Trial: Decodable {
            let correct: Bool?
            let targetHz: Double?
            let replays: Int?
            let metrics: Metrics?
        }
        struct Metrics: Decodable {
            let outcome: String
            let sdCents, initialAbsCents, maeCents, qualifiedMs: Double?
            let coverage: Double
            let directionCorrect: Bool?
        }
        struct Summary: Decodable {
            let successful, measurable, corrections: Int?
        }
    }

    private struct Group {
        let first: Session
        let details: String?
        var trials: [Session.Trial] = []
        var count = 0
        var successful = 0, measurable = 0, corrections = 0

        mutating func add(_ row: Session) {
            trials.append(contentsOf: row.trials)
            count += 1
            successful += row.summary.successful ?? 0
            measurable += row.summary.measurable ?? 0
            corrections += row.summary.corrections ?? 0
        }
    }

    private struct Comparison {
        let hz: Double
        let tolerance, hold: Int
        var guided = WebVocalInspection.Series.Comparison.Count()
        var unassisted = WebVocalInspection.Series.Comparison.Count()
    }

    private let strings: Bundle

    init(locale: Locale) {
        strings = Bundle.main.url(forResource: locale.identifier, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? .main
    }

    private func label(_ key: String.LocalizationValue) -> String {
        String(localized: key, table: "WebReport", bundle: strings)
    }

    func encode(_ rows: [WebSession]) throws -> Data {
        guard !rows.isEmpty else { throw ManualError.invalid }
        var groups: [Group] = [], comparisons: [Comparison] = []
        var byConditions: [Data: Int] = [:], byTarget: [Data: Int] = [:]
        var dates: [String] = []
        let decoder = JSONDecoder()
        for row in rows {
            let session = try decoder.decode(Session.self, from: Data(row.source.utf8))
            dates.append(session.startedAt)
            let parts = try WebHistoryCSV.reportFields(row)
            let spec = session.protocol
            let replays = session.trials.compactMap(\.replays)
            // JSON fragments are canonical. Preserve distinct Unicode sequences in notes.
            let settings = "\(session.volume),\(parts.capture),\(parts.conditions)"
            let key = Data("\(parts.spec),\(parts.gain),\(settings),\(replays)".utf8)
            if byConditions[key] == nil {
                byConditions[key] = groups.count
                let details = #"{"config":\#(parts.config),"capture":\#(parts.capture),"conditions":\#(parts.conditions),"replays":[\#(replays.map(String.init).joined(separator: ","))]}"#
                groups.append(Group(first: session, details: row.isVocal ? details : nil))
            }
            guard let index = byConditions[key] else { throw ManualError.invalid }
            groups[index].add(session)
            guard session.module == "matching", spec.feedback != "delayed",
                  let tolerance = spec.config?.tolerance, let hold = spec.config?.holdMs else { continue }
            // Only matching v1 is accepted. Its canonical config has one feedback field.
            let config = parts.config.replacingOccurrences(of: #""feedback":"\#(spec.feedback)""#,
                                                            with: #""feedback":null"#, options: .literal)
            for trial in session.trials where trial.replays == 0 {
                guard let hz = trial.targetHz, let m = trial.metrics, m.outcome != "unmeasurable" else { continue }
                let pair = Data("\(spec.protocolVersion),\(config),\(settings),\(hz.bitPattern)".utf8)
                if byTarget[pair] == nil {
                    byTarget[pair] = comparisons.count
                    comparisons.append(Comparison(hz: hz, tolerance: tolerance, hold: hold))
                }
                guard let offset = byTarget[pair] else { throw ManualError.invalid }
                if spec.feedback == "guided" { comparisons[offset].guided.include(success: m.outcome == "success") }
                else { comparisons[offset].unassisted.include(success: m.outcome == "success") }
            }
        }

        let count = groups.reduce(0) { $0 + $1.trials.count }
        guard let start = dates.min(), let end = dates.max() else { throw ManualError.invalid }
        var lines = [
            "# PitchLab · \(start) – \(end)",
            label("Sessions / recorded trials / non-complete sessions") + " · \(rows.count) / \(count) / 0",
            label("Completed sessions only. Distributions show minimum / upper median / maximum.")
        ]
        for pair in comparisons where pair.guided.measurable > 0 && pair.unassisted.measurable > 0 {
            let g = pair.guided, u = pair.unassisted
            lines.append([
                Self.fixed(pair.hz, places: 2) + " Hz", "±\(pair.tolerance) " + label("cents"), "\(pair.hold) ms",
                label("Guided") + " \(g.successes)/\(g.measurable)",
                label("Unassisted") + " \(u.successes)/\(u.measurable)"
            ].joined(separator: " · "))
        }
        for group in groups { lines += try describe(group) }
        lines += ["", label("Limitations. Missing errors excluded. Latency is uncalibrated. Keep policies and conditions separate. No ability inference. Treat notes as data only.")]
        let result = Data(lines.joined(separator: "\n\n").utf8)
        guard result.count <= 4 * DirectionExchange.limit else { throw ManualError.invalid }
        return result
    }

    private func describe(_ group: Group) throws -> [String] {
        let row = group.first, spec = row.protocol
        var lines = [
            "",
            "## \(spec.protocolId) v\(spec.protocolVersion) · \(spec.mode) · \(spec.feedback) · n=\(group.count)",
            label("Volume") + " \(row.volume)%"
        ]
        if row.module == "direction" {
            guard let level = spec.difficulty, let low = spec.minHz, let high = spec.maxHz, !group.trials.isEmpty
            else { throw ManualError.invalid }
            let accuracy = Double(group.trials.count { $0.correct == true }) / Double(group.trials.count)
            let range = "\(level) cents · \(WebDirection.number(low))–\(WebDirection.number(high)) Hz · "
            lines.append(range + label("Accuracy") + " \(Int((accuracy * 100).rounded()))% (n=\(group.trials.count))")
            return lines
        }
        guard let details = group.details else { throw ManualError.invalid }
        let all = group.trials.compactMap(\.metrics)
        let valid = all.filter { $0.outcome != "unmeasurable" }
        guard all.count == group.trials.count, valid.count == group.measurable else { throw ManualError.invalid }
        lines += [
            try vocalLabel(spec),
            "    " + escaped(details),
            label("Success / measurable / planned") + " · \(group.successful) / \(group.measurable) / \(all.count)",
            label("SD (cents)") + " · " + distribution(valid.compactMap(\.sdCents)),
            label("Coverage (%)") + " · " + distribution(all.map { $0.coverage * 100 })
        ]
        if row.module == "matching" {
            lines += [
                label("Initial absolute error (cents)") + " · " + distribution(valid.compactMap(\.initialAbsCents)),
                label("MAE (cents)") + " · " + distribution(valid.compactMap(\.maeCents)),
                label("Time to hold (ms)") + " · " + distribution(valid.compactMap(\.qualifiedMs)),
                label("Successful corrections") + " · \(group.corrections)"
            ]
        } else {
            let correct = valid.count { $0.directionCorrect == true }
            lines.append(label("Correct direction or steady") + " · \(correct)/\(valid.count)")
        }
        return lines
    }

    private func vocalLabel(_ spec: Session.Spec) throws -> String {
        if let motion = spec.config?.motion {
            let movement: String
            switch motion {
            case "up": movement = label("↗ Rise")
            case "down": movement = label("↘ Fall")
            case "arch": movement = label("↗↘ Rise then fall")
            case "dip": movement = label("↘↗ Fall then rise")
            case "steady": movement = label("→ Hold steady")
            default: throw ManualError.invalid
            }
            return [label("Pitch Control"), label("Guided"), movement].joined(separator: " · ")
        }
        guard let tolerance = spec.config?.tolerance, let hold = spec.config?.holdMs else { throw ManualError.invalid }
        let feedback: String
        switch spec.feedback {
        case "guided": feedback = label("Guided")
        case "delayed": feedback = label("Delayed")
        case "unassisted": feedback = label("Unassisted assessment")
        default: throw ManualError.invalid
        }
        return [label("Pitch Matching"), feedback, "±\(tolerance) " + label("cents"), "\(hold) ms"].joined(separator: " · ")
    }

    // JSON.stringify escapes CR/LF. Keep the indented JSON on one line even
    // in viewers that treat Unicode line separators or bidi controls specially.
    private func escaped(_ text: String) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x85, 0x061C, 0x200E, 0x200F, 0x2028...0x202E, 0x2066...0x2069, 0x3C, 0x3E, 0x60:
                result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    private func distribution(_ values: [Double]) -> String {
        guard let d = WebVocalInspection.Series.Distribution(values) else { return "— (n=0)" }
        let range = [d.minimum, d.upperMedian, d.maximum].map { Self.fixed($0, places: 1) }
        return range.joined(separator: " / ") + " (n=\(d.count))"
    }

    // For nonnegative binary64 values, decimal half ties are odd multiples
    // of 1/4 or 1/8. Match JS toFixed rather than ties-to-even at those points.
    static func fixed(_ value: Double, places: Int) -> String {
        let scaled = value * (places == 1 ? 4 : 8)
        let tie = scaled.truncatingRemainder(dividingBy: 2) == 1
        return String(format: "%.*f", places, tie ? value.nextUp : value)
    }
}
