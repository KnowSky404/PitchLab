import Foundation
import Testing
@testable import PitchLabCore

struct ComparisonRecordTests {
    typealias Round = ComparisonRound
    typealias Row = ComparisonRecord
    let date = Date(timeIntervalSince1970: 1_700_000_000.125)

    private func sample(_ exercise: Round.Exercise = .gain, _ mode: Round.Mode = .practice,
                        version: String = "0.1.0", edge: UInt32 = 0) throws -> Row {
        var n = 0
        var round = try Round(exercise: exercise, mode: mode, volume: 35) {
            defer { n += 1 }
            return exercise != .gain && n < (mode == .practice ? 12 : 24) ? edge : 0
        }
        for i in 0..<round.count {
            if i > 0 { try round.more() }
            let end = Double(i * 5000 + 3000)
            if i == 0 && mode == .practice { try round.ended(at: 1250); try round.more() }
            try round.ended(at: end)
            try round.answer(.first, at: end + 37.625)
        }
        return try Row.completed(round, id: UUID(), version: version, rate: 48000, start: date,
                                 end: date.addingTimeInterval(130), elapsed: 130_000)
    }

    @Test func bothProtocolsAtBothEdges() throws {
        let tasks: [Round.Exercise] = [.gain] + Round.Difference.allCases.map { .pitch($0) }
        for task in tasks {
            for mode in [Round.Mode.practice, .assessment] {
                for edge: UInt32 in [0, 1, .max] {
                    let r = try sample(task, mode, edge: edge)
                    let data = try Row.backup([r], at: date)
                    let restored = try #require(Row.read(data).first)
                    #expect(restored.wire == r.wire)
                    #expect(restored.exercise == task && restored.mode == mode)
                    #expect(restored.report[0].accuracy == 0.5)
                    #expect(restored.responses[0].ms == 37.625)
                    #expect(restored.responses[0].replays == (mode == .practice ? 1 : 0))
                    #expect(try Row.backup([restored], at: date) == data)
                }
            }
        }
    }

    @Test func writerVersionsAndPropertyOrder() throws {
        for v in ["000.0000.0-dev.0001", "0.0.0", "1.2.3-alpha.0", "0.3.0-beta.1", "9999.99.9-rc.9999"] {
            let r = try sample(version: v)
            let raw = try Row.backup([r], at: date)
            let changed = String(decoding: raw, as: UTF8.self)
                .replacingOccurrences(of: #""valid":true,"reason":null"#, with: #""reason":null,"valid":true"#)
            #expect(try Row.read(Data(changed.utf8)).first?.wire == r.wire)
            #expect(r.appVersion == v)
        }
        for v in ["1.02.3-beta.1", "1.2.3-rc.00", "1.2.3+4", "1.2.3-dev.99999", "1.2.3-nightly.1"] {
            #expect(throws: Error.self) { try sample(version: v) }
        }
    }

    @Test func rejectWireAndProtocolDamage() throws {
        let r = try sample()
        let raw = try Row.backup([r], at: date)
        let text = String(decoding: raw, as: UTF8.self)
        func reject(_ bad: String) {
            #expect(text != bad)
            #expect(throws: Error.self) { try Row.read(Data(bad.utf8)) }
        }
        reject("\u{feff}" + text)
        reject(text + "\n")
        reject(String(text.dropLast()))
        #expect(throws: Error.self) { try Row.read(raw + Data([0xff])) }
        for (a, b) in [
            ("pitchlab-exercises", "pitchlab\\u002dexercises"), ("digital-gain-order", "future"),
            ("\"protocolVersion\":1", "\"protocolVersion\":2"), ("\"volume\":35", "\"volume\":true"),
            ("\"volume\":35", "\"volume\":35,\"key\":0"), ("\"volume\":35", "\"volume\":35,\"volume\":35"),
            ("\"volume\":35", "\"volume\":035"), ("\"volume\":35", "\"volume\":35.0"),
            ("\"volume\":35", "\"volume\":3.5e1"), ("\"volume\":35", "\"volume\":1e999"),
            ("\"response\":0", "\"response\":-0"), ("\"response\":0", "\"response\":2"),
            ("\"order\":1,", "\"order\":2,"), ("\"valid\":true", "\"valid\":false"),
            ("\"reason\":null", "\"reason\":\"\""), ("48000", "7999"), ("\"frequencyHz\":440", "\"frequencyHz\":441"),
            ("\"replays\":1", "\"replays\":33"), ("\"durationMs\":130000", "\"durationMs\":12999"),
            ("\"onsetMs\":600", "\"onsetMs\":601"), ("\"attackMs\":12", "\"attackMs\":10"),
            ("0.08", "0.16"), ("0.16", "0.17"), ("2023-11-14", "2023-02-29"),
            (r.id, "00000000-0000-4000-7000-000000000000"), (r.id, "A0000000-0000-4000-8000-000000000000")
        ] { reject(text.replacingOccurrences(of: a, with: b)) }
        let assessment = try sample(.pitch(.one), .assessment)
        let p = String(decoding: try Row.backup([assessment]), as: UTF8.self)
        reject(p.replacingOccurrences(of: "\"replays\":0", with: "\"replays\":1"))
        reject(p.replacingOccurrences(of: "\"frequencyHz\":110,", with: "\"frequencyHz\":110.000001,"))
        reject(text.replacingOccurrences(of: r.wire, with: r.wire + "," + r.wire))
    }

    @Test func noImplicitCompletionOrEviction() throws {
        let r = try Round(exercise: .gain, mode: .practice, volume: 35)
        #expect(throws: Error.self) {
            try Row.completed(r, id: UUID(), version: "0.1.0", rate: 48000, start: date, end: date, elapsed: 100000)
        }
        #expect(throws: Error.self) { try Row.read(Data(repeating: 0, count: Row.limit + 1)) }
        let rows = try (0...256).map { _ in try sample() }
        #expect(try Row.read(Row.backup(Array(rows.prefix(256)))).count == 256)
        #expect(throws: Error.self) { try Row.backup(rows) }
        let long = try (0..<256).map { _ in try sample(.pitch(.one), .assessment) }
        #expect(throws: Error.self) { try Row.backup(long) }
    }
}
