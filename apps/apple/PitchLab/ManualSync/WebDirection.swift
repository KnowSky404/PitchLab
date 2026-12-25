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
        let appVersion, sessionId, startedAt, endedAt: String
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
        let firstHz, secondHz, responseTimeMs: Double
        let response: String
        let replayCount: Int
    }

    init(_ source: String) throws {
        guard let session = try? JSONDecoder().decode(Session.self, from: Data(source.utf8)),
              session.sessionId.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              session.appVersion.wholeMatch(of: /[A-Za-z0-9._-]{1,128}/) != nil,
              (1...100).contains(session.volume), session.durationMs >= 0,
              let mode = DirectionMode(rawValue: session.protocol.mode),
              session.trials.count == mode.trialCount
        else { throw ManualError.invalid }

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        func timestamp(_ text: String) throws -> Date {
            guard text.hasPrefix("20"), text.count == 24, let date = formatter.date(from: text),
                  formatter.string(from: date) == text else { throw ManualError.invalid }
            return date
        }
        startedAt = try timestamp(session.startedAt)
        endedAt = try timestamp(session.endedAt)
        sessionID = session.sessionId
        self.mode = mode
        level = session.protocol.difficulty

        let conditions = try Self.conditions(session.protocol, mode: mode)
        let count = mode.trialCount
        var increases = 0
        var score = 0
        var trials: [String] = []
        var detail: [DetailTrial] = []
        for (i, trial) in session.trials.enumerated() {
            let higher = trial.secondHz > trial.firstHz
            let cents = higher ? level : -level
            let expected: DirectionAnswer = higher ? .higher : .lower
            let hit = trial.response == expected.rawValue
            let p = session.protocol
            guard (p.minHz...p.maxHz).contains(trial.firstHz),
                  (p.minHz...p.maxHz).contains(trial.secondHz),
                  abs(1200 * log2(trial.secondHz / trial.firstHz) - Double(cents)) <= 1e-6,
                  let response = DirectionAnswer(rawValue: trial.response), trial.responseTimeMs >= 0,
                  (0...9_007_199_254_740_991).contains(trial.replayCount),
                  mode == .practice || trial.replayCount == 0 else { throw ManualError.invalid }
            if higher { increases += 1 }
            if hit { score += 1 }
            let order = i + 1
            detail.append(DetailTrial(
                id: order, response: response, expected: expected, correct: hit,
                firstHz: trial.firstHz, secondHz: trial.secondHz, signedCents: cents,
                responseTimeMs: trial.responseTimeMs, replayCount: trial.replayCount
            ))
            let times = #""responseTimeMs":\#(Self.number(trial.responseTimeMs)),"replayCount":\#(trial.replayCount)"#
            let tones = #""firstHz":\#(Self.number(trial.firstHz)),"secondHz":\#(Self.number(trial.secondHz))"#
            trials.append(
                #"{"order":\#(order),"trialId":"\#(session.sessionId)-\#(order)",\#(tones),"signedCents":\#(cents),"# +
                #""response":"\#(trial.response)","correct":\#(hit),\#(times),"valid":true,"reason":null}"#
            )
        }
        guard increases == count / 2 else { throw ManualError.invalid }
        correct = score

        // Web sorts before summation. The order matters for binary64 timing values.
        let times = session.trials.map(\.responseTimeMs).sorted()
        let mean = times.reduce(0, +) / Double(count)
        let median = (times[count / 2 - 1] + times[count / 2]) / 2
        guard mean.isFinite, median.isFinite else { throw ManualError.invalid }
        let accuracy = Self.number(Double(score) / Double(count))
        let summary = #"{"valid":\#(count),"invalid":0,"answered":\#(count),"correct":\#(score),"omissions":0,"# +
            #""accuracy":\#(accuracy),"meanMs":\#(Self.number(mean)),"medianMs":\#(Self.number(median))}"#
        let numericGain = 0.16 * Double(session.volume) / 100
        let gain = Self.number(numericGain)
        let expected = #"{"schemaVersion":1,"appVersion":"\#(session.appVersion)","sessionId":"\#(session.sessionId)","# +
            #""module":"direction","protocol":\#(conditions),"volume":\#(session.volume),"gain":\#(gain),"volumeChange":null,"# +
            #""startedAt":"\#(session.startedAt)","endedAt":"\#(session.endedAt)","durationMs":\#(Self.number(session.durationMs)),"# +
            #""status":"completed","trials":[\#(trials.joined(separator: ","))],"summary":\#(summary)}"#
        guard expected.utf8.elementsEqual(source.utf8) else { throw ManualError.invalid }
        detailTrials = detail
        detailConditions = DetailConditions(
            minHz: session.protocol.minHz, maxHz: session.protocol.maxHz,
            volumePercent: session.volume, gain: numericGain, allowsReplay: mode == .practice
        )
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
