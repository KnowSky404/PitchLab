import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct PracticePlaybackTests {
    /// Exercise the state machine only. No player, session, microphone or real data.
    static func completed(
        level: Int = 200, volume: Double = 0.25, replayVolume: Double? = nil,
        omitFirst: Bool = false, mode: DirectionMode = .practice, minHz: Double = 110, draw: Double = 0.25,
        scope: UUID? = nil, interrupt: Bool = false, authorizedMode: DirectionMode? = nil
    ) throws -> (DirectionRound, PracticePlayback) {
        var round = try DirectionRound(mode: mode, level: level, minHz: minHz) { draw }
        var signal = scope.map { PracticePlayback(retaining: authorizedMode ?? mode, in: $0) } ?? PracticePlayback()
        for index in 1...mode.trialCount {
            let first = round.play()
            var token = try #require(first)
            if !omitFirst || index != 1 { signal.observe(round, volume: volume) }
            if index == 1 && mode == .practice {
                if scope == nil || interrupt { round.interrupt() }
                else { round.finish(token: token, success: true, now: 80) }
                let replay = round.play()
                signal.observe(round, volume: replayVolume ?? volume)
                round.finish(token: token, success: true, now: 90)
                token = try #require(replay)
            }
            round.finish(token: token, success: true, now: 100)
            round.answer(.higher, now: 200)
            round.next()
        }
        return (round, signal)
    }

    @Test func requiresEveryAttemptAtOneExactLevel() throws {
        let (round, signal) = try Self.completed()
        let key = try #require(signal.conditions(for: round, id: signal.id))
        #expect(key.volume == 0.25)
        #expect(key.gain == 0.04)
        // Decode only the synthetic PCM buffer; no audio session or speaker.
        let tone = try #require(ReferenceTone(firstHz: 440, secondHz: 880, volume: key.volume))
        let samples = tone.waveData().dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        let peak = samples.map { abs(Int($0)) }.max()
        #expect(samples.count == 48_000)
        #expect(peak == Int((Double(Int16.max) * key.gain).rounded()))
        #expect(signal.conditions(for: round, id: UUID()) == nil)
        for (session, evidence) in [
            try Self.completed(omitFirst: true), try Self.completed(replayVolume: Double(0.25).nextUp),
            try Self.completed(volume: .nan), try Self.completed(volume: 0),
            try Self.completed(mode: .assessment), try Self.completed(minHz: 120)
        ] {
            #expect(evidence.conditions(for: session, id: evidence.id) == nil)
        }
    }

    // Recreate pre-consent v1 files explicitly for compatibility tests.
    @MainActor private func seedLegacy(_ round: DirectionRound, signal: PracticePlayback, in store: HistoryStore,
                            root: URL, includeConditions: Bool = true) throws {
        let row = try #require(store.entries.first { $0.id == signal.id })
        let folder = PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let detail = PracticeDetailFolder.Detail(
            summary: row, trials: try #require(round.completedPracticeTrials).map(PracticeDetailFolder.Trial.init),
            conditions: includeConditions ? signal.conditions(for: round, id: row.id) : nil
        )
        try JSONEncoder().encode(detail).write(to: folder.file(row.id), options: .withoutOverwriting)
    }

    @MainActor
    @Test func onlyDistinctVerifiedDevicePracticesCanMatch() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        @MainActor
        func save(level: Int = 200, volume: Double = 0.25, legacy: Bool = false) throws -> HistoryEntry {
            let (round, signal) = try Self.completed(level: level, volume: volume, scope: store.answerScope)
            let ok = store.record(round, id: signal.id, playback: legacy ? nil : signal)
            try #require(ok)
            if legacy { try seedLegacy(round, signal: signal, in: store, root: root, includeConditions: false) }
            return try #require(store.entries.first { $0.id == signal.id })
        }
        let a = try save()
        let b = try save()
        let otherVolume = try save(volume: Double(0.25).nextUp)
        let otherLevel = try save(level: 400)
        let legacy = try save(legacy: true)
        let alsoLegacy = try save(legacy: true)
        let reopened = HistoryStore(root: root)
        #expect(reopened.canCompareDevicePractices(a, b))
        #expect(!reopened.canCompareDevicePractices(a, a))
        let details = PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
        #expect(details.load(otherVolume)?.conditions?.volume == Double(0.25).nextUp)
        #expect(!reopened.canCompareDevicePractices(a, otherVolume))
        #expect(!reopened.canCompareDevicePractices(a, otherLevel))
        #expect(!reopened.canCompareDevicePractices(a, legacy))
        #expect(!reopened.canCompareDevicePractices(legacy, alsoLegacy))
        #expect(reopened.devicePracticeTrials(legacy)?.count == 10)
        let before = try reopened.transferRows(.exchange)
        let summaries = try reopened.entries.map { try ExchangeRow(apple: $0) }
        #expect(before.count == summaries.count)
        #expect(before.allSatisfy { summaries.contains($0) })
        let copyRoot = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: copyRoot) }
        let imported = HistoryStore(root: copyRoot)
        try imported.importManual([a, b], expected: [])
        let folder = "device-practice-details-v1"
        try FileManager.default.copyItem(at: root.appending(path: folder), to: copyRoot.appending(path: folder))
        #expect(!imported.canCompareDevicePractices(a, b))
        #expect(reopened.clearDevicePracticeDetails() == .cleared)
        #expect(!reopened.canCompareDevicePractices(a, b))
        let after = try reopened.transferRows(.exchange)
        #expect(before == after)
        #expect(reopened.entries.count == 6)
    }

    @MainActor
    @Test func generatedEndpointsMatchAtEveryLevel() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        for level in DirectionRound.levels {
            let (low, a) = try Self.completed(level: level, draw: 0, scope: store.answerScope)
            let (high, b) = try Self.completed(level: level, draw: Double(1).nextDown, scope: store.answerScope)
            #expect(store.record(low, id: a.id, playback: a))
            #expect(store.record(high, id: b.id, playback: b))
            let first = try #require(store.entries.first { $0.id == a.id })
            let second = try #require(store.entries.first { $0.id == b.id })
            #expect(store.canCompareDevicePractices(first, second))
        }
    }

    @MainActor
    @Test func impossibleOctavePairsLoseComparisonOnly() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let (round, a) = try Self.completed(level: 1200)
        let (other, b) = try Self.completed(level: 1200)
        #expect(store.record(round, id: a.id, playback: a))
        #expect(store.record(other, id: b.id, playback: b))
        try seedLegacy(round, signal: a, in: store, root: root)
        try seedLegacy(other, signal: b, in: store, root: root)
        let entries = store.entries
        try #require(entries.count == 2)
        let folder = PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
        let file = folder.file(a.id)
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file))
        var detail = try #require(object as? [String: Any])
        let original = try #require(detail["trials"] as? [[String: Any]])
        let cases: [(Double, Double, Bool)] = [
            (110, 220, false), (880, 440, false),
            (220, 440, true), (440, 220, true),
            (Double(220).nextDown, 440, true), (Double(440).nextUp, 220, true),
            (219.999, 439.998, false), (440.002, 220.001, false),
            (300, 600.00001, false)
        ]
        for (first, second, expected) in cases {
            var trials = original
            let cents = first < second ? 1200 : -1200
            let index = try #require(trials.firstIndex { ($0["cents"] as? Int) == cents })
            trials[index]["firstHz"] = first
            trials[index]["secondHz"] = second
            detail["trials"] = trials
            try JSONSerialization.data(withJSONObject: detail).write(to: file)
            #expect(store.canCompareDevicePractices(entries[0], entries[1]) == expected)
            let row = try #require(entries.first { $0.id == a.id })
            #expect(store.devicePracticeTrials(row)?.count == 10)
        }
    }

    @MainActor
    @Test func unsupportedConditionsDoNotHideValidTrials() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let (round, a) = try Self.completed()
        let (second, b) = try Self.completed()
        #expect(store.record(round, id: a.id, playback: a))
        #expect(store.record(second, id: b.id, playback: b))
        try seedLegacy(round, signal: a, in: store, root: root)
        try seedLegacy(second, signal: b, in: store, root: root)
        let entries = store.entries
        try #require(entries.count == 2)
        #expect(store.canCompareDevicePractices(entries[0], entries[1]))
        let folder = PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
        let file = folder.file(entries[0].id)
        let bytes = try Data(contentsOf: file)
        struct LegacyDetail: Decodable {
            let version: Int
            let summary: HistoryEntry
            let trials: [PracticeDetailFolder.Trial]
        }
        let legacy = try JSONDecoder().decode(LegacyDetail.self, from: bytes)
        #expect(legacy.version == 1)
        #expect(legacy.summary == entries[0])
        #expect(legacy.trials.count == 10)
        let object = try JSONSerialization.jsonObject(with: bytes)
        var detail = try #require(object as? [String: Any])
        let valid = try #require(detail["conditions"] as? [String: Any])
        let changes: [String: Any] = ["profile": "future", "gain": 0.05, "volume": "unknown", "newField": true]
        for (field, value) in changes {
            var invalid = valid
            invalid[field] = value
            detail["conditions"] = invalid
            try JSONSerialization.data(withJSONObject: detail).write(to: file)
            #expect(!store.canCompareDevicePractices(entries[0], entries[1]))
            #expect(store.devicePracticeTrials(entries[0])?.count == 10)
        }
    }
}
