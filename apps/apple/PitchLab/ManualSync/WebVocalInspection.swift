import Foundation
import PitchLabCore

/// Reconstruct the Web writer's completed vocal record. Retain no
/// source rows, capture metadata, settings or condition text in the result.
struct WebVocalInspection: Equatable, Sendable {
    let id: String
    let control: Bool
    let assessment: Bool
    let startedAt, endedAt: Date
    let toleranceCents: Int?
    let motion: String?
    let feedback: String
    let successes: Int
    let measurable: Int
    let trials: Int
    let hasConditions: Bool
    let tracedTrials: Int

    private enum Status: String, Decodable { case completed, incomplete, invalid, abandoned }

    private struct Session: Decodable {
        let appVersion, sessionId, module, startedAt: String
        let endedAt: String?
        let status: Status
        let durationMs: Double
        let volume: Int
        let conditions: [String: String]
        let capture: Capture
        let `protocol`: ProtocolData
        let trials: [Trial]
    }

    private struct DSP: Decodable, CustomStringConvertible {
        let description: String

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let enabled = try? value.decode(Bool.self) {
                description = String(enabled)
            } else {
                let name = try value.decode(String.self)
                guard name == "all" || name == "remote-only" else { throw ManualError.invalid }
                description = "\"\(name)\""
            }
        }
    }

    private struct Capture: Decodable {
        let rateHz: Int
        let sampleRate, channelCount: Int?
        let echoCancellation, noiseSuppression, autoGainControl: DSP?

        var canonical: String {
            #"{"rateHz":\#(rateHz),"sampleRate":\#(literal(sampleRate)),"channelCount":\#(literal(channelCount)),"# +
                #""echoCancellation":\#(literal(echoCancellation)),"noiseSuppression":\#(literal(noiseSuppression)),"# +
                #""autoGainControl":\#(literal(autoGainControl))}"#
        }
    }

    private struct ProtocolData: Decodable { let config: Config }
    private struct Config: Decodable {
        let feedback: String
        let motion, source: String?
        let minHz, maxHz: Double?
        let targets: [Double]?
        let holdMs, tolerance: Int?
    }

    private struct Trial: Decodable {
        let targetHz: Double?
        let replays: Int
        let trace: [[Double?]]?
        let metrics: Metrics
    }

    private struct Metrics: Decodable {
        let frames: Int
        let validMs: Double
        let sdCents: Double?
        let outcome: String
        let startHz, changeCents, turnCents, consistency: Double?
        let directionCorrect: Bool?
        let initialCents, finalCents, maeCents, medianAbsCents, rmseCents, inTuneFraction: Double?
        let longestMs, entryMs, qualifiedMs: Double?
        let corrected: Bool?
    }

    // Match JSON.stringify on well-formed Unicode without escaping slashes,
    // composing characters or accepting alternative spellings of escapes.
    private static func quoted(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 8: result += "\\b"
            case 9: result += "\\t"
            case 10: result += "\\n"
            case 12: result += "\\f"
            case 13: result += "\\r"
            case 34: result += "\\\""
            case 92: result += "\\\\"
            case 0..<32: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    // Even a stopped assessment with two measured trials can only contribute
    // a transient duplicate-detection key. It has no restorable projection.
    enum Check {
        case interrupted(String)
        case completed(WebVocalInspection)
    }

    init(_ text: String) throws {
        guard case .completed(let row) = try Self.check(text, settingsOnly: false) else {
            throw ManualError.invalid
        }
        self = row
    }

    static func check(_ text: String, settingsOnly: Bool) throws -> Check {
        guard let s = try? JSONDecoder().decode(Session.self, from: Data(text.utf8)),
              s.sessionId.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              s.appVersion.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              (1...100).contains(s.volume),
              [s.capture.sampleRate, s.capture.channelCount, s.capture.rateHz].compactMap({ $0 })
                .allSatisfy({ (1...9_007_199_254_740_991).contains($0) })
        else { throw ManualError.invalid }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard let start = formatter.date(from: s.startedAt), formatter.string(from: start) == s.startedAt
        else { throw ManualError.invalid }
        let c = s.protocol.config
        let control = s.module == "control"
        let count = c.feedback == "unassisted" ? 3 : 1
        let n = s.trials.count
        guard n <= count, s.durationMs >= Double(5000 * n),
              (s.status == .completed) == (n == count),
              (s.status == .incomplete) == (s.endedAt == nil) else { throw ManualError.invalid }
        let end = try s.endedAt.map { stamp in
            guard let date = formatter.date(from: stamp), formatter.string(from: date) == stamp, date >= start
            else { throw ManualError.invalid }
            return date
        }
        if s.status != .completed {
            // VocalRun saves only begin() until finish(). Phase and in-flight
            // responses are never serialized. Trace consent is fixed for the run.
            guard settingsOnly, s.status != .incomplete || (n == 0 && s.durationMs == 0),
                  s.trials.allSatisfy({ ($0.trace == nil) == (s.trials.first?.trace == nil) })
            else { throw ManualError.invalid }
        }
        let keys = ["device", "system", "output", "microphone", "volume", "noise", "notes"]
        let fields = try keys.map { key in
            guard let value = s.conditions[key], value.utf16.count <= 150 else { throw ManualError.invalid }
            return "\"\(key)\":\(Self.quoted(value))"
        }
        let conditions = "{" + fields.joined(separator: ",") + "}"
        let capture = s.capture.canonical
        let spec = try Self.specification(s.module, c, count)
        var trials = [String]()
        var inclusive = true
        var legacy = !control
        for (i, trial) in s.trials.enumerated() {
            let m = trial.metrics
            guard (0...126).contains(m.frames), (0...5000).contains(m.validMs),
                  m.validMs <= Double(m.frames * 60), (m.frames == 0) == (m.validMs == 0),
                  (m.sdCents == nil) == (m.frames == 0), (0...5000).contains(m.sdCents ?? 0),
                  m.validMs >= 2000 || m.outcome == "unmeasurable",
                  trial.replays == 0 || (trial.replays == 1 && !control && c.feedback == "guided")
            else { throw ManualError.invalid }
            let fields = control ? try Self.glide(trial, c) : try Self.match(trial, c)
            let serialized: String
            if let points = trial.trace {
                // The same decoder verifies local archives and rollback. Only
                // check cancellation in the caller handling an external selection.
                let samples = try Self.observations(points)
                guard let trace = try? VocalResponseTrace(samples) else { throw ManualError.invalid }
                // Web v1 has no marker. One rule must reproduce every traced trial.
                if inclusive { inclusive = try Self.matches(trace, trial, c, legacy: false) }
                if legacy { legacy = try Self.matches(trace, trial, c, legacy: true) }
                guard inclusive || legacy else { throw ManualError.invalid }
                let pairs = samples.map { "[\(number($0.elapsedMs)),\(number($0.frequencyHz))]" }
                serialized = "[" + pairs.joined(separator: ",") + "]"
            } else {
                serialized = "null"
            }
            let metrics = #"{"frames":\#(m.frames),"validMs":\#(number(m.validMs)),"coverage":\#(number(m.validMs / 5000)),"# +
                #""sdCents":\#(number(m.sdCents)),"outcome":"\#(m.outcome)",\#(fields)}"#
            trials.append(#"{"trialId":"\#(s.sessionId)-\#(i + 1)","targetHz":\#(number(trial.targetHz)),"# +
                #""replays":\#(trial.replays),"trace":\#(serialized),"metrics":\#(metrics)}"#)
        }
        let yes = s.trials.filter { $0.metrics.outcome == "success" }.count
        let no = s.trials.filter { $0.metrics.outcome == "failure" }.count
        let measured = yes + no
        let rate = measured == 0 ? "null" : number(Double(yes) / Double(measured))
        let corrections = s.trials.filter { $0.metrics.corrected == true }.count
        let invalid = s.status == .invalid ? 1 : 0
        let abandoned = s.status == .abandoned ? 1 : 0
        let summary = #"{"completed":\#(n),"successful":\#(yes),"unsuccessful":\#(no),"measurable":\#(measured),"# +
            #""unmeasurable":\#(n - measured),"invalid":\#(invalid),"abandoned":\#(abandoned),"# +
            #""missing":\#(count - n),"successRate":\#(rate),"corrections":\#(corrections)}"#
        let expected = #"{"schemaVersion":2,"appVersion":"\#(s.appVersion)","sessionId":"\#(s.sessionId)","module":"\#(s.module)","# +
            #""startedAt":"\#(s.startedAt)","endedAt":\#(s.endedAt.map(quoted) ?? "null"),"durationMs":\#(number(s.durationMs)),"volume":\#(s.volume),"# +
            #""conditions":\#(conditions),"capture":\#(capture),"status":"\#(s.status.rawValue)","protocol":\#(spec),"# +
            #""trials":[\#(trials.joined(separator: ","))],"summary":\#(summary)}"#
        guard expected.utf8.elementsEqual(text.utf8) else { throw ManualError.invalid }
        guard s.status == .completed else { return .interrupted(ExchangeRow.key(s.sessionId)) }
        guard let end else { throw ManualError.invalid }
        return .completed(Self(s, start: start, end: end, yes: yes, measured: measured))
    }

    private init(_ s: Session, start: Date, end: Date, yes: Int, measured: Int) {
        let c = s.protocol.config
        id = ExchangeRow.key(s.sessionId)
        control = s.module == "control"
        assessment = c.feedback == "unassisted"
        hasConditions = s.conditions.values.contains { !$0.isEmpty }
        tracedTrials = s.trials.count { $0.trace != nil }
        startedAt = start
        toleranceCents = c.tolerance
        endedAt = end
        motion = c.motion
        feedback = c.feedback
        successes = yes
        measurable = measured
        trials = s.trials.count
    }

    private static func observations(_ points: [[Double?]]) throws -> [VocalResponseTrace.Observation] {
        guard points.count <= 126 else { throw ManualError.invalid }
        return try points.map { pair in
            guard pair.count == 2, let ms = pair[0] else { throw ManualError.invalid }
            return .init(elapsedMs: ms, frequencyHz: pair[1])
        }
    }

    private static func matches(
        _ trace: VocalResponseTrace, _ trial: Trial, _ config: Config, legacy: Bool
    ) throws -> Bool {
        let m = trial.metrics
        func same(_ x: Double?, _ y: Double?) -> Bool {
            guard let x, let y else { return x == nil && y == nil }
            return abs(x - y) < 1e-7
        }
        func core(_ frames: Int, _ valid: Double, _ sd: Double?, _ outcome: String) -> Bool {
            m.frames == frames && same(m.validMs, valid) && same(m.sdCents, sd) && m.outcome == outcome
        }
        if let motion = config.motion.flatMap(VocalControl.Motion.init(rawValue:)) {
            let v = try VocalControl.evaluate(trace, motion: motion)
            return core(v.frames, v.validMs, v.sdCents, v.outcome.rawValue)
                && same(m.startHz, v.startHz) && same(m.changeCents, v.changeCents)
                && same(m.turnCents, v.turnCents) && same(m.consistency, v.consistency)
                && m.directionCorrect == v.directionCorrect
        }
        guard let hz = trial.targetHz,
              let hold = config.holdMs.flatMap(VocalMatching.Hold.init(rawValue:)),
              let tolerance = config.tolerance.flatMap(VocalMatching.Tolerance.init(rawValue:))
        else { throw ManualError.invalid }
        let v = try legacy
            ? VocalMatching.evaluateLegacyWebImport(trace, targetHz: hz, tolerance: tolerance, hold: hold)
            : VocalMatching.evaluate(trace, targetHz: hz, tolerance: tolerance, hold: hold)
        let direction = m.initialCents.flatMap { first in m.finalCents.map { last in
            last > first ? "up" : last < first ? "down" : "steady"
        } }
        let reduction = m.initialCents.flatMap { first in m.finalCents.map { abs(first) - abs($0) } }
        return core(v.frames, v.validMs, v.sdCents, v.outcome.rawValue)
            && same(m.initialCents, v.initialCents) && same(m.finalCents, v.finalCents)
            && same(m.maeCents, v.maeCents) && same(m.medianAbsCents, v.medianAbsCents)
            && same(m.rmseCents, v.rmseCents) && same(m.inTuneFraction, v.inTuneFraction)
            && same(m.longestMs, v.longestMs) && same(m.entryMs, v.entryMs)
            && same(m.qualifiedMs, v.qualifiedMs) && same(reduction, v.reductionCents)
            && direction == v.correction?.rawValue && m.corrected == v.corrected
    }

    private static func specification(_ module: String, _ c: Config, _ count: Int) throws -> String {
        let config: String
        let reference: String
        let replay: String
        if module == "control" {
            guard c.feedback == "guided", let motion = c.motion, ["up", "down", "steady", "arch", "dip"].contains(motion)
            else { throw ManualError.invalid }
            config = #"{"kind":"control","motion":"\#(motion)","feedback":"guided"}"#
            reference = "null"
            replay = "none"
        } else {
            guard module == "matching", ["guided", "delayed", "unassisted"].contains(c.feedback),
                  let source = c.source, ["fixed", "anchor", "set", "random"].contains(source),
                  let low = c.minHz, let high = c.maxHz, low >= 65, low <= high, high <= 1000,
                  let targets = c.targets, targets.count <= 32, targets.allSatisfy({ (low...high).contains($0) }),
                  source == "set" ? !targets.isEmpty : targets.count == (source == "random" ? 0 : 1),
                  let hold = c.holdMs, [500, 1000, 2000].contains(hold),
                  let tolerance = c.tolerance, [10, 25, 50, 100].contains(tolerance)
            else { throw ManualError.invalid }
            config = #"{"kind":"matching","feedback":"\#(c.feedback)","source":"\#(source)","minHz":\#(number(low)),"maxHz":\#(number(high)),"# +
                #""targets":[\#(targets.map { number($0) }.joined(separator: ","))],"holdMs":\#(hold),"tolerance":\#(tolerance)}"#
            reference = #"{"waveform":"sine","durationMs":820,"gapMs":0,"peakGain":0.16,"attackMs":12,"releaseMs":35,"guardMs":350,"tuningHz":440}"#
            replay = c.feedback == "guided" ? "restart-once" : "none"
        }
        let mode = count == 3 ? "assessment" : "practice"
        return #"{"protocolId":"vocal-\#(module)","protocolVersion":1,"mode":"\#(mode)","feedback":"\#(c.feedback)","# +
            #""trialCount":\#(count),"config":\#(config),"# +
            #""detector":{"algorithm":"YIN","version":1,"minHz":60,"maxHz":1050,"frameMs":64,"hopMs":40,"minRms":0.003,"minConfidence":0.87,"smoothing":"none"},"# +
            #""rules":{"responseMs":5000,"gapMs":60,"minCoverage":0.4,"stableMs":240,"maxSpreadCents":45,"changeCents":80,"consistency":0.65,"steadySdCents":35,"bins":10},"# +
            #""reference":\#(reference),"replay":"\#(replay)"}"#
    }

    private static func glide(_ trial: Trial, _ c: Config) throws -> String {
        let m = trial.metrics
        let turn = c.motion == "arch" || c.motion == "dip"
        guard trial.targetHz == nil, (0...1).contains(m.consistency ?? 0),
              (59.9999999...1050.0000001).contains(m.startHz ?? 440),
              abs(m.changeCents ?? 0) <= 5000, abs(m.turnCents ?? 0) <= 5000,
              turn || m.turnCents == nil,
              (m.changeCents == nil && m.turnCents == nil) || m.startHz != nil,
              m.frames != 0 || (m.startHz == nil && m.consistency == nil)
        else { throw ManualError.invalid }
        if let correct = m.directionCorrect {
            guard m.startHz != nil, let change = m.changeCents, let consistency = m.consistency,
                  let motion = c.motion, let sd = m.sdCents,
                  m.outcome == (correct && consistency >= 0.65 ? "success" : "failure")
            else { throw ManualError.invalid }
            let sign = motion == "up" || motion == "arch" ? 1.0 : -1.0
            if turn {
                guard let pivot = m.turnCents else { throw ManualError.invalid }
                // Web compares pivot and end directly. Only their differences from
                // start survive. At the rounding boundary keep the stored decision.
                let second = (pivot - change) * sign
                let rounding = 4 * max(80.0, abs(pivot), abs(change)).ulp
                if pivot * sign < 80 || abs(second - 80) > rounding {
                    guard correct == (min(pivot * sign, second) >= 80) else { throw ManualError.invalid }
                }
            } else {
                guard correct == (motion == "steady" ? sd <= 35 : change * sign >= 80) else { throw ManualError.invalid }
            }
        } else if m.outcome != "unmeasurable" { throw ManualError.invalid }
        return #""startHz":\#(number(m.startHz)),"changeCents":\#(number(m.changeCents)),"turnCents":\#(number(m.turnCents)),"# +
            #""consistency":\#(number(m.consistency)),"directionCorrect":\#(literal(m.directionCorrect))"#
    }

    private static func match(_ trial: Trial, _ c: Config) throws -> String {
        let m = trial.metrics
        guard let target = trial.targetHz, let low = c.minHz, let high = c.maxHz, let targets = c.targets,
              (low...high).contains(target), targets.isEmpty || targets.contains(target),
              let holdMs = c.holdMs, let tolerance = c.tolerance, let longest = m.longestMs,
              (0...m.validMs).contains(longest), (0...1).contains(m.inTuneFraction ?? 0),
              (0...5000).contains(m.entryMs ?? 0), (0...5000).contains(m.qualifiedMs ?? 0),
              (m.entryMs == nil) == ((m.inTuneFraction ?? 0) == 0),
              (m.qualifiedMs != nil) == (longest >= Double(holdMs)),
              longest <= (m.inTuneFraction ?? 0) * m.validMs + 1e-7,
              (m.rmseCents ?? 0) + 1e-7 >= (m.maeCents ?? 0)
        else { throw ManualError.invalid }
        for value in [m.maeCents, m.medianAbsCents, m.rmseCents, m.inTuneFraction] {
            guard (value == nil) == (m.frames == 0), (0...5000).contains(value ?? 0) else { throw ManualError.invalid }
        }
        if let qualified = m.qualifiedMs {
            guard let entry = m.entryMs, qualified >= entry + Double(holdMs) else { throw ManualError.invalid }
        }
        let outcome = m.validMs < 2000 ? "unmeasurable" : (m.qualifiedMs == nil ? "failure" : "success")
        guard m.outcome == outcome else { throw ManualError.invalid }
        var reduction: Double?
        var direction = "null"
        var corrected = false
        if let first = m.initialCents, let last = m.finalCents {
            guard m.validMs >= 240, abs(first) <= 5000, abs(last) <= 5000 else { throw ManualError.invalid }
            reduction = abs(first) - abs(last)
            let movement = last > first ? "up" : (last < first ? "down" : "steady")
            direction = #""\#(movement)""#
            let limit = Double(tolerance) + 1e-8
            corrected = outcome == "success" && abs(first) > limit && abs(last) <= limit
        } else {
            guard m.initialCents == nil, m.finalCents == nil, longest < 240 else { throw ManualError.invalid }
        }
        guard m.corrected == corrected else { throw ManualError.invalid }
        return #""initialCents":\#(number(m.initialCents)),"finalCents":\#(number(m.finalCents)),"# +
            #""initialAbsCents":\#(number(m.initialCents.map(abs))),"finalAbsCents":\#(number(m.finalCents.map(abs))),"# +
            #""maeCents":\#(number(m.maeCents)),"medianAbsCents":\#(number(m.medianAbsCents)),"rmseCents":\#(number(m.rmseCents)),"# +
            #""inTuneFraction":\#(number(m.inTuneFraction)),"longestMs":\#(number(longest)),"entryMs":\#(number(m.entryMs)),"# +
            #""qualifiedMs":\#(number(m.qualifiedMs)),"reductionCents":\#(number(reduction)),"correction":\#(direction),"corrected":\#(corrected)"#
    }
}

private func number(_ value: Double?) -> String {
    guard let value else { return "null" }
    return (value < 0 ? "-" : "") + WebDirection.number(abs(value))
}

private func literal<T: CustomStringConvertible>(_ value: T?) -> String {
    value?.description ?? "null"
}

extension WebVocalInspection {
    /// Keep the original result even at a legacy scoring boundary. No notes or capture fields.
    struct Response {
        let outcome: VocalSummary.Outcome
        let frames: Int
        let coverage: Double
        let targetHz: Double?
        let startHz: Double?
        let replayed: Bool
        let trace: [VocalResponseTrace.Observation]?
    }

    func responses(from source: String) throws -> (tolerance: Int?, holdMs: Int?, trials: [Response]) {
        guard try Self(source) == self else { throw ManualError.conflict }
        let session = try JSONDecoder().decode(Session.self, from: Data(source.utf8))
        let responses = try session.trials.map { trial in
            let m = trial.metrics
            guard let result = VocalSummary.Outcome(rawValue: m.outcome) else { throw ManualError.invalid }
            return Response(outcome: result, frames: m.frames, coverage: m.validMs / VocalResponseTrace.responseMs,
                            targetHz: trial.targetHz, startHz: m.startHz, replayed: trial.replays > 0,
                            trace: try trial.trace.map(Self.observations))
        }
        return (session.protocol.config.tolerance, session.protocol.config.holdMs, responses)
    }
}

extension WebVocalInspection {
    /// Presentation values only. The grouping key, IDs and response traces never leave the reader.
    struct Series: Sendable {
        let control: Bool
        let count: Int
        let recent: [Point]
        let comparisons: [Comparison]

        let report: Report

        struct Report: Sendable {
            let successes, measurable, trials, direction, corrections: Int
            let coverage, stability, initialError, meanError, holdMs: Distribution?
        }

        struct Distribution: Sendable, Equatable {
            let count: Int
            let minimum, upperMedian, maximum: Double

            init?(_ values: [Double]) {
                guard !values.isEmpty else { return nil }
                let ordered = values.sorted()
                count = ordered.count
                minimum = ordered[0]
                // Web rounds the zero-based halfway index up for even samples.
                upperMedian = ordered[ordered.count / 2]
                maximum = ordered[ordered.count - 1]
            }
        }

        struct Comparison: Sendable {
            let hz: Double
            var guided = Count()
            var unassisted = Count()

            struct Count: Sendable {
                var successes = 0
                var measurable = 0
                mutating func include(success: Bool) {
                    measurable += 1
                    if success { successes += 1 }
                }
            }
        }

        struct Point: Sendable {
            let startedAt: Date
            let measurable, trials: Int
            let coverage: Double
            let success, stability, initialError, meanError, holdMs, direction: Double?
        }
    }

    /// Compute on demand, outside the main actor, over the verified local Web archive only.
    actor SeriesReader {
        private struct Key: Equatable {
            let spec: String
            let volume: Int
            let capture: String
            let conditions: [String: Data]
            let replays: [Int]

            // The strict Web reader only accepts vocal-matching version 1.
            // Compare its complete target configuration except feedback.
            func canPair(_ other: Key, _ first: Config, _ second: Config) -> Bool {
                volume == other.volume && capture == other.capture && conditions == other.conditions
                    && first.source == second.source && first.targets == second.targets
                    && first.minHz == second.minHz && first.maxHz == second.maxHz
                    && first.holdMs == second.holdMs && first.tolerance == second.tolerance
            }

            init(_ row: Session) throws {
                spec = try WebVocalInspection.specification(row.module, row.protocol.config, row.trials.count)
                volume = row.volume
                capture = row.capture.canonical
                // Web compares exact Unicode code units, unlike Swift String equality.
                conditions = row.conditions.mapValues { Data($0.utf8) }
                replays = row.trials.map(\.replays)
            }
        }

        func read(_ archive: [WebSession], selected: String) throws -> Series {
            guard let row = archive.first(where: { $0.id == selected }),
                  case .vocal(let reference, let source) = row,
                  Set(archive.map(\.id)).count == archive.count
            else { throw ManualError.conflict }
            let decoder = JSONDecoder()
            let chosen = try decoder.decode(Session.self, from: Data(source.utf8))
            let key = try Key(chosen)
            // Limit this detail to eligible pitches in the selected session. A
            // repeated target in an assessment must not multiply the counts.
            var comparisons = [Double: Series.Comparison]()
            if !reference.control, reference.feedback != "delayed" {
                for trial in chosen.trials where trial.replays == 0 && trial.metrics.outcome != "unmeasurable" {
                    if let hz = trial.targetHz { comparisons[hz] = .init(hz: hz) }
                }
            }
            let date = ISO8601DateFormatter()
            date.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var group: [Metrics] = []
            var points: [Series.Point] = []
            for item in archive {
                try Task.checkCancellation()
                guard case .vocal(let info, let text) = item else { continue }
                guard try WebVocalInspection(text) == info else { throw ManualError.conflict }
                let session = try decoder.decode(Session.self, from: Data(text.utf8))
                let candidate = try Key(session)
                if !comparisons.isEmpty, !info.control, info.feedback != "delayed",
                   key.canPair(candidate, chosen.protocol.config, session.protocol.config) {
                    for trial in session.trials where trial.replays == 0 && trial.metrics.outcome != "unmeasurable" {
                        guard let hz = trial.targetHz else { continue }
                        let success = trial.metrics.outcome == "success"
                        if info.feedback == "guided" {
                            comparisons[hz]?.guided.include(success: success)
                        } else if info.feedback == "unassisted" {
                            comparisons[hz]?.unassisted.include(success: success)
                        }
                    }
                }
                guard candidate == key else { continue }
                guard let start = date.date(from: session.startedAt) else { throw ManualError.invalid }
                let all = session.trials.map(\.metrics)
                group.append(contentsOf: all)
                let measured = all.filter { $0.outcome != "unmeasurable" }
                func mean(_ values: [Double]) -> Double? {
                    values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
                }
                func rate(_ count: Int) -> Double? {
                    measured.isEmpty ? nil : Double(count) / Double(measured.count)
                }
                points.append(Series.Point(
                    startedAt: start, measurable: info.measurable, trials: info.trials,
                    coverage: all.reduce(0.0) { $0 + $1.validMs / VocalResponseTrace.responseMs } / Double(all.count),
                    success: rate(info.successes), stability: mean(measured.compactMap(\.sdCents)),
                    initialError: mean(measured.compactMap(\.initialCents).map { abs($0) }),
                    meanError: mean(measured.compactMap(\.maeCents)), holdMs: mean(measured.compactMap(\.qualifiedMs)),
                    direction: info.control ? rate(measured.count { $0.directionCorrect == true }) : nil
                ))
            }
            // Report every eligible trial in the selected settings group. Keep the
            // five-session display limit and cross-policy comparison separate.
            try Task.checkCancellation()
            let valid = group.filter { $0.outcome != "unmeasurable" }
            let report = Series.Report(
                successes: valid.count { $0.outcome == "success" },
                measurable: valid.count, trials: group.count,
                direction: valid.count { $0.directionCorrect == true },
                corrections: group.count { $0.corrected == true },
                coverage: Series.Distribution(group.map { $0.validMs / VocalResponseTrace.responseMs * 100 }),
                stability: Series.Distribution(valid.compactMap(\.sdCents)),
                initialError: Series.Distribution(valid.compactMap(\.initialCents).map { abs($0) }),
                meanError: Series.Distribution(valid.compactMap(\.maeCents)),
                holdMs: Series.Distribution(valid.compactMap(\.qualifiedMs))
            )
            let latest = points.sorted { $0.startedAt > $1.startedAt }.prefix(5)
            let paired = comparisons.values.filter { $0.guided.measurable > 0 && $0.unassisted.measurable > 0 }
            return Series(control: reference.control, count: points.count, recent: Array(latest.reversed()),
                          comparisons: paired.sorted { $0.hz < $1.hz }, report: report)
        }
    }
}
