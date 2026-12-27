import Foundation

/// A verified, completed v1 block. No externally supplied key or summary is trusted.
public struct ComparisonRecord: Identifiable, Sendable {
    public enum Failure: Error { case invalid, capacity, conflict }
    public static let maxRows = 256
    public static let limit = 2_097_152
    public let id, appVersion, startedAt, endedAt: String
    public let exercise: ComparisonRound.Exercise
    public let mode: ComparisonRound.Mode
    public let volume, sampleRateHz: Int
    public let durationMs: Double
    public let responses: [ComparisonRound.Response]
    public var report: [ComparisonRound.Statistic] { ComparisonRound.statistics(responses, exercise: exercise) }
    public let wire: String

    private static func timestamp(_ date: Date) -> String {
        let format = ISO8601DateFormatter()
        format.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return format.string(from: date)
    }

    /// The Web reader uses proleptic Gregorian dates, including year 0000.
    private static func utc(_ s: String) throws -> String {
        guard s.wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z/) != nil else {
            throw Failure.invalid
        }
        let n = s.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard n.count == 7, (1...12).contains(n[1]), n[3] < 24, n[4] < 60, n[5] < 60 else { throw Failure.invalid }
        let leap = n[0] % 4 == 0 && (n[0] % 100 != 0 || n[0] % 400 == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...days[n[1] - 1]).contains(n[2]) else { throw Failure.invalid }
        return s
    }

    private static func supported(_ version: String) -> Bool {
        version.wholeMatch(of: /[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}(?:-dev\.[0-9]{1,4})?/) != nil ||
        version.wholeMatch(of: /(?:(?:0|[1-9][0-9]{0,3})\.){2}(?:0|[1-9][0-9]{0,3})-(?:alpha|beta|rc)\.(?:0|[1-9][0-9]{0,3})/) != nil
    }

    public static func read(_ data: Data) throws -> [Self] {
        var reader = try ExerciseWire.Reader(data)
        let root = try reader.read(.backup)
        guard try root.string("format") == "pitchlab-exercises", try root.number("version") == 1 else {
            throw Failure.invalid
        }
        _ = try utc(root.string("exportedAt"))
        var seen = Set<String>()
        return try root.list("attempts").map {
            let row = try Self($0)
            guard seen.insert(row.id).inserted else { throw Failure.conflict }
            return row
        }
    }

    public static func backup(_ rows: [Self], at date: Date = .now) throws -> Data {
        guard rows.count <= maxRows else { throw Failure.capacity }
        guard Set(rows.map(\.id)).count == rows.count else { throw Failure.conflict }
        let time = try utc(timestamp(date))
        let text = #"{"format":"pitchlab-exercises","version":1,"exportedAt":"\#(time)","attempts":["# +
            rows.map(\.wire).joined(separator: ",") + "]}"
        guard text.utf8.count <= limit else { throw Failure.capacity }
        return Data(text.utf8)
    }

    /// Build once at answer time and pass through exactly the same validator as Files.
    public static func completed(_ round: ComparisonRound, id: UUID, version: String, rate: Int,
                                 start: Date, end: Date, elapsed: Double) throws -> Self {
        guard let answers = round.completed, supported(version), elapsed.isFinite, elapsed > 0, elapsed <= 86_400_000 else {
            throw Failure.invalid
        }
        let decimal = ExerciseWire.decimal
        func event(_ onset: Int, _ hz: Double, _ peak: Double) -> String {
            #"{"waveform":"sine","onsetMs":\#(onset),"durationMs":400,"attackMs":12,"releaseMs":25,"frequencyHz":\#(decimal(hz)),"peakGain":\#(decimal(peak))}"#
        }
        let trials = answers.map { r in
            let pair = r.pair
            let tones = event(0, pair.firstHz, pair.firstPeak) + "," + event(600, pair.secondHz, pair.secondPeak)
            return #"{"order":\#(r.number),"events":[\#(tones)],"response":\#(r.choice.rawValue),"responseMs":\#(decimal(r.ms)),"replays":\#(r.replays),"valid":true,"reason":null}"#
        }.joined(separator: ",")
        let mode = round.mode == .practice ? "practice" : "assessment"
        let text = #"{"schemaVersion":1,"attemptId":"\#(id.uuidString.lowercased())","appVersion":"\#(version)","# +
            #""protocolId":"\#(round.exercise.protocolID)","protocolVersion":\#(round.exercise.protocolVersion),"mode":"\#(mode)","status":"completed","# +
            #""startedAt":"\#(timestamp(start))","endedAt":"\#(timestamp(end))","durationMs":\#(decimal(elapsed)),"# +
            #""conditions":{"tuningHz":440,"volume":\#(round.volume),"sampleRateHz":\#(rate),"alternatives":2,"guess":"uniform"},"# +
            #""plannedTrials":\#(answers.count),"trials":[\#(trials)]}"#
        var reader = try ExerciseWire.Reader(Data(text.utf8))
        let record = try Self(reader.read(.row))
        guard record.exercise == round.exercise else { throw Failure.invalid }
        return record
    }

    private init(_ row: ExerciseWire.Map) throws {
        id = try row.string("attemptId")
        appVersion = try row.string("appVersion")
        startedAt = try Self.utc(row.string("startedAt"))
        endedAt = try Self.utc(row.string("endedAt"))
        durationMs = try row.number("durationMs")
        guard id.wholeMatch(of: /[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}/) != nil,
              Self.supported(appVersion), endedAt >= startedAt, durationMs > 0,
              try row.number("schemaVersion") == 1, try row.number("protocolVersion") == 1,
              try row.string("status") == "completed", case .object(let c) = row.values["conditions"],
              try c.number("tuningHz") == 440, try c.number("alternatives") == 2, try c.string("guess") == "uniform"
        else { throw Failure.invalid }
        volume = try c.integer("volume", 1...100)
        sampleRateHz = try c.integer("sampleRateHz", 8000...192000)
        switch try row.string("mode") {
        case "practice": mode = .practice
        case "assessment": mode = .assessment
        default: throw Failure.invalid
        }

        let factor = mode == .practice ? 1 : 2
        let trials = try row.list("trials")
        guard trials.count == 12 * factor, try row.number("plannedTrials") == Double(trials.count) else {
            throw Failure.invalid
        }
        let pairs = try trials.map { try Self.pair($0.list("events")) }
        switch try row.string("protocolId") {
        case "digital-gain-order": exercise = .gain
        case "pitch-direction-roving":
            let p = pairs[0]
            guard let difference = ComparisonRound.Difference.allCases.first(where: {
                Self.near(max(p.firstHz, p.secondHz), min(p.firstHz, p.secondHz) * pow(2, Double($0.rawValue) / 1200))
            }) else { throw Failure.invalid }
            exercise = .pitch(difference)
        default: throw Failure.invalid
        }

        var remaining = (exercise == .gain ? [0, 6, 6, 0] : [1, 2, 2, 1, 1, 2, 2, 1]).map { $0 * factor }
        var minimum = 0.0
        var results = [ComparisonRound.Response]()
        for (i, t) in trials.enumerated() {
            let pair = pairs[i]
            try Self.verify(pair, exercise)
            let key = pair.key(for: exercise)
            let sign = exercise == .gain ? 0 : 4 * key.rawValue
            let cell = sign + (pair.firstPeak == 0.16 ? 2 : 0) + (pair.secondPeak == 0.16 ? 1 : 0)
            remaining[cell] -= 1
            guard remaining[cell] >= 0, try t.number("order") == Double(i + 1),
                  let choice = try ComparisonRound.Choice(rawValue: t.integer("response", 0...1)) else {
                throw Failure.invalid
            }
            let ms = try t.number("responseMs")
            let replays = try t.integer("replays", 0...(mode == .practice ? 32 : 0))
            minimum += Double(1000 * (1 + replays)) + ms
            results.append(.init(number: i + 1, pair: pair, choice: choice, key: key, ms: ms, replays: replays))
        }
        guard remaining.allSatisfy({ $0 == 0 }), minimum <= durationMs else { throw Failure.invalid }
        responses = results
        wire = row.wire
    }

    private static func pair(_ events: [ExerciseWire.Map]) throws -> ComparisonRound.Pair {
        guard events.count == 2 else { throw Failure.invalid }
        for (i, e) in events.enumerated() {
            guard try e.string("waveform") == "sine", try e.number("onsetMs") == Double(i * 600),
                  try e.number("durationMs") == 400, try e.number("attackMs") == 12, try e.number("releaseMs") == 25,
                  try (110...880).contains(e.number("frequencyHz")), try [0.08, 0.16].contains(e.number("peakGain"))
            else { throw Failure.invalid }
        }
        return try .init(events[0].number("frequencyHz"), events[1].number("frequencyHz"),
                         events[0].number("peakGain"), events[1].number("peakGain"))
    }

    private static func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) <= 16 * Double.ulpOfOne * b }

    private static func verify(_ pair: ComparisonRound.Pair, _ task: ComparisonRound.Exercise) throws {
        switch task {
        case .gain:
            guard pair.firstHz == 440, pair.secondHz == 440 else { throw Failure.invalid }
        case .pitch(let difference):
            let ratio = pow(2, Double(difference.rawValue) / 1200)
            let lower = min(pair.firstHz, pair.secondHz)
            let grid = 4_294_967_296.0
            let u = (log(lower / 110) / log(8 / ratio) * grid).rounded()
            guard u >= 0, u < grid, near(lower, 110 * pow(8 / ratio, u / grid)),
                  near(max(pair.firstHz, pair.secondHz), lower * ratio) else { throw Failure.invalid }
        }
    }
}
