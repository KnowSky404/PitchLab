import Foundation
import PitchLabCore

/// Verifies the compact JSON.stringify(parseSession(...)) representation of a
/// completed Web Direction v1 session. Never synthesize trials from an Apple score.
struct WebDirection {
    let sessionID: String
    let startedAt, endedAt: Date
    let mode: DirectionMode
    let level: Int
    let correct: Int
    let detailConditions: DetailConditions
    let detailTrials: [DetailTrial]

    struct DetailTrial: Identifiable {
        let id: Int
        let response: DirectionAnswer
        let expected: DirectionAnswer
        let correct: Bool
        let firstHz, secondHz: Double
        let signedCents: Int
        let responseTimeMs: Double
        let replayCount: Int
    }

    struct DetailConditions: Equatable {
        let minHz, maxHz: Double
        let volumePercent: Int
        let gain: Double
        let allowsReplay: Bool
    }

    // Decode only independent values. Reconstruct the entire canonical record,
    // including field order, constants, nulls and derived metrics, then compare
    // bytes. This also rejects repeated or unknown keys that Codable can ignore.
    private struct Session: Decodable {
        let appVersion, sessionId, startedAt: String
        let endedAt: String?
        let volumeChange: VolumeChange?
        let status: Status
        let `protocol`: Conditions
        let volume: Int
        let durationMs: Double
        let trials: [Trial]
    }

    private struct Conditions: Decodable {
        let mode: String
        let difficulty: Int
        let minHz, maxHz: Double
    }

    private struct Trial: Decodable {
        let firstHz, secondHz: Double
        let responseTimeMs: Double?
        let response, reason: String?
        let replayCount: Int
    }

    private enum Status: String, Decodable { case completed, incomplete, abandoned, invalid }

    private struct VolumeChange: Decodable {
        let to: Int
        let atMs: Double
    }

    init(_ source: String) throws {
        let session = try Self.decode(source)
        guard session.status == .completed else { throw ManualError.invalid }
        let result = try Self.verify(session, source: source)
        guard let end = result.end else { throw ManualError.invalid }
        startedAt = result.start
        endedAt = end
        sessionID = session.sessionId
        mode = result.mode
        level = session.protocol.difficulty
        detailTrials = result.detail
        correct = result.detail.count(where: \.correct)
        detailConditions = DetailConditions(
            minHz: session.protocol.minHz, maxHz: session.protocol.maxHz,
            volumePercent: session.volume, gain: 0.16 * Double(session.volume) / 100, allowsReplay: mode == .practice
        )
    }

    /// Only the sync settings checker can accept an interrupted round. Its transient
    /// identity is needed for duplicate detection. Never construct a history row for it.
    static func inspectForSettings(_ source: String) throws -> (key: String, completedMode: DirectionMode?) {
        let session = try decode(source)
        let result = try verify(session, source: source)
        return (ExchangeRow.key(session.sessionId), session.status == .completed ? result.mode : nil)
    }

    private static func timestamp(_ text: String) throws -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard text.hasPrefix("20"), text.count == 24, let date = formatter.date(from: text),
              formatter.string(from: date) == text else { throw ManualError.invalid }
        return date
    }

    private static func decode(_ source: String) throws -> Session {
        guard let session = try? JSONDecoder().decode(Session.self, from: Data(source.utf8)),
              session.sessionId.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              session.appVersion.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              (1...100).contains(session.volume), session.durationMs >= 0,
              (session.status == .incomplete) == (session.endedAt == nil)
        else { throw ManualError.invalid }
        return session
    }

    private static func verify(_ session: Session, source: String) throws
        -> (mode: DirectionMode, start: Date, end: Date?, detail: [DetailTrial]) {
        guard let mode = DirectionMode(rawValue: session.protocol.mode),
              session.trials.count <= mode.trialCount else { throw ManualError.invalid }
        let start = try timestamp(session.startedAt)
        let end = try session.endedAt.map(timestamp)
        let ended = session.endedAt.map { "\"\($0)\"" } ?? "null"
        var change = "null"
        if let value = session.volumeChange {
            guard session.status == .abandoned, (1...100).contains(value.to), value.to != session.volume,
                  (0...session.durationMs).contains(value.atMs) else { throw ManualError.invalid }
            change = #"{"to":\#(value.to),"atMs":\#(number(value.atMs))}"#
        }
        let p = session.protocol
        let conditions = try Self.conditions(p, mode: mode)
        let count = mode.trialCount
        var increases = 0
        var score = 0
        var invalid = 0
        var times: [Double] = []
        var trials: [String] = []
        var detail: [DetailTrial] = []
        for (i, trial) in session.trials.enumerated() {
            let higher = trial.secondHz > trial.firstHz
            let cents = higher ? p.difficulty : -p.difficulty
            let expected: DirectionAnswer = higher ? .higher : .lower
            guard (p.minHz...p.maxHz).contains(trial.firstHz),
                  (p.minHz...p.maxHz).contains(trial.secondHz),
                  abs(1200 * log2(trial.secondHz / trial.firstHz) - Double(cents)) <= 1e-6,
                  (0...9_007_199_254_740_991).contains(trial.replayCount),
                  mode == .practice || trial.replayCount == 0 else { throw ManualError.invalid }
            if higher { increases += 1 }
            let order = i + 1
            let outcome: String
            if let raw = trial.response {
                guard let response = DirectionAnswer(rawValue: raw), let time = trial.responseTimeMs, time >= 0,
                      trial.reason == nil else { throw ManualError.invalid }
                let hit = response == expected
                if hit { score += 1 }
                times.append(time)
                outcome = #""response":"\#(raw)","correct":\#(hit),"responseTimeMs":\#(number(time))"#
                if session.status == .completed {
                    detail.append(DetailTrial(
                        id: order, response: response, expected: expected, correct: hit,
                        firstHz: trial.firstHz, secondHz: trial.secondHz, signedCents: cents,
                        responseTimeMs: time, replayCount: trial.replayCount
                    ))
                }
            } else {
                guard order == session.trials.count, trial.responseTimeMs == nil else { throw ManualError.invalid }
                switch (session.status, trial.reason) {
                case (.incomplete, nil), (.incomplete, "pending"), (.invalid, "audio"),
                     (.invalid, "cancelled"), (.abandoned, "abandoned"): break
                default: throw ManualError.invalid
                }
                outcome = #""response":null,"correct":null,"responseTimeMs":null"#
            }
            if trial.reason != nil { invalid += 1 }
            let reason = trial.reason.map { "\"\($0)\"" } ?? "null"
            let tones = #""firstHz":\#(number(trial.firstHz)),"secondHz":\#(number(trial.secondHz))"#
            trials.append(
                #"{"order":\#(order),"trialId":"\#(session.sessionId)-\#(order)",\#(tones),"signedCents":\#(cents),"# +
                #"\#(outcome),"replayCount":\#(trial.replayCount),"valid":\#(trial.reason == nil),"reason":\#(reason)}"#
            )
        }
        let n = times.count
        guard (session.status == .completed) == (n == count),
              increases <= count / 2, trials.count - increases <= count / 2 else { throw ManualError.invalid }
        // Web sorts before summation. An unanswered round has no timing or accuracy.
        times.sort()
        var metrics = #""accuracy":null,"meanMs":null,"medianMs":null"#
        if n > 0 {
            let mean = times.reduce(0, +) / Double(n)
            let median = (times[(n - 1) / 2] + times[n / 2]) / 2
            guard mean.isFinite, median.isFinite else { throw ManualError.invalid }
            let accuracy = number(Double(score) / Double(n))
            metrics = #""accuracy":\#(accuracy),"meanMs":\#(number(mean)),"medianMs":\#(number(median))"#
        }
        let summary = #"{"valid":\#(trials.count - invalid),"invalid":\#(invalid),"answered":\#(n),"correct":\#(score),"# +
            #""omissions":\#(count - n),\#(metrics)}"#
        let gain = number(0.16 * Double(session.volume) / 100)
        let expected = #"{"schemaVersion":1,"appVersion":"\#(session.appVersion)","sessionId":"\#(session.sessionId)","# +
            #""module":"direction","protocol":\#(conditions),"volume":\#(session.volume),"gain":\#(gain),"volumeChange":\#(change),"# +
            #""startedAt":"\#(session.startedAt)","endedAt":\#(ended),"durationMs":\#(number(session.durationMs)),"# +
            #""status":"\#(session.status.rawValue)","trials":[\#(trials.joined(separator: ","))],"summary":\#(summary)}"#
        guard expected.utf8.elementsEqual(source.utf8) else { throw ManualError.invalid }
        return (mode, start, end, detail)
    }

    private static func conditions(_ p: Conditions, mode: DirectionMode) throws -> String {
        guard DirectionRound.levels.contains(p.difficulty), p.minHz > 0,
              p.minHz * pow(2, Double(p.difficulty) / 1200) < p.maxHz * pow(2, -Double(p.difficulty) / 1200)
        else { throw ManualError.invalid }
        let practice = mode == .practice
        let feedback = practice ? "immediate" : "final"
        return #"{"protocolId":"pitch-direction","protocolVersion":1,"mode":"\#(p.mode)","difficulty":\#(p.difficulty),"# +
            #""minHz":\#(number(p.minHz)),"maxHz":\#(number(p.maxHz)),"tuningHz":440,"waveform":"sine","# +
            #""durationMs":400,"gapMs":200,"attackMs":12,"releaseMs":25,"gainPolicy":"fixed","peakGain":0.16,"# +
            #""replay":\#(practice),"feedback":"\#(feedback)","trialCount":\#(mode.trialCount)}"#
    }

    /// Swift and JavaScript use shortest round-tripping digits, but switch
    /// notation at different exponents. All variable doubles here are nonnegative.
    static func number(_ value: Double) -> String {
        if value == 0 { return "0" }
        let text = String(value)
        guard let e = text.firstIndex(of: "e"), let exponent = Int(text[text.index(after: e)...]) else {
            return text.hasSuffix(".0") ? String(text.dropLast(2)) : text
        }
        let mantissa = text[..<e]
        if !(-6...20).contains(exponent) {
            return "\(mantissa)e\(exponent > 0 ? "+" : "")\(exponent)"
        }
        let digits = mantissa.filter { $0 != "." }
        if exponent < 0 { return "0." + String(repeating: "0", count: -exponent - 1) + digits }
        let n = exponent + 1
        if n < digits.count { return digits.prefix(n) + "." + digits.dropFirst(n) }
        return digits + String(repeating: "0", count: n - digits.count)
    }
}

extension WebDirection {
    struct Accuracy: Sendable, Identifiable {
        let id: String
        let startedAt: Date
        let correct, total: Int
    }

    actor TrendReader {
        func read(_ rows: [ExchangeRow], selected: String) throws -> [Accuracy] {
            try Task.checkCancellation()
            guard let row = rows.first(where: { $0.id == selected }), row.isWeb else { throw ManualError.conflict }
            let reference = try WebDirection(row.source)
            var points: [Accuracy] = []
            var seen = Set<String>()
            for item in rows {
                try Task.checkCancellation()
                guard item.isWeb, seen.insert(item.id).inserted else { throw ManualError.conflict }
                guard item.mode == reference.mode, item.level == reference.level else { continue }
                let web = try WebDirection(item.source)
                // The canonical v1 decoder fixes the remaining protocol fields, including tuning and timing.
                guard web.detailConditions == reference.detailConditions else { continue }
                points.append(Accuracy(id: item.id, startedAt: web.startedAt, correct: web.correct, total: item.total))
            }
            guard points.count >= 2 else { return [] }
            return Array(points.sorted { $0.startedAt > $1.startedAt }.prefix(5).reversed())
        }
    }
}
