import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct VocalIntegrationTests {
    @Test func signedFeedbackRoundsTinyErrorsToUnsignedZero() {
        for language in ["en_US", "zh_Hans_CN"] {
            let locale = Locale(identifier: language)
            for value in [-0.04999, -0.0, 0.0, 0.04999] {
                #expect(VocalResponseDetails.signedCents(value, locale: locale) == "0.0")
            }
            for (input, output) in [(0.05, "0.1"), (0.15, "0.1"), (0.25, "0.3"), (0.35, "0.3"), (1.75, "1.8")] {
                #expect(VocalResponseDetails.signedCents(input, locale: locale) == "+" + output)
                #expect(VocalResponseDetails.signedCents(-input, locale: locale) == "-" + output)
            }
            #expect(VocalResponseDetails.signedCents(0.0501, locale: locale) == "+0.1")
            #expect(VocalResponseDetails.signedCents(-0.0501, locale: locale) == "-0.1")
        }
    }

    @Test func referenceUsesWebTimingWithSeparateExplorerBounds() throws {
        let ref = try #require(ReferenceTone(matchingHz: 440, volume: 0.35))
        let wave = ref.waveData()
        #expect(wave.count == 44 + 39_360 * 2)
        let samples = wave.dropFirst(44).withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
        #expect(samples.first == 0 && samples.last == 0)
        let peak = samples.map { abs(Int($0)) }.max() ?? 0
        #expect((1_830...1_836).contains(peak))
        #expect(ReferenceTone(matchingHz: 1_001, volume: 0.35) == nil)
        #expect(ReferenceTone(matchingHz: 440, volume: 0) == nil)
        #expect(ReferenceTone(frequency: 440, volume: 0.35)?.waveData() == wave)
        for midi in [36, 95] {
            let note = try Note(midi: midi)
            let explorer = try #require(ReferenceTone(frequency: note.frequency, volume: 0.35))
            #expect(explorer.waveData().count == 44 + 39_360 * 2)
        }
    }

    @Test func validateTargetKinds() {
        var setup = MatchingSetup()
        setup.frequency = "440,5"
        #expect(setup.exercise(anchor: 0) != nil)
        setup.frequency = "nan"
        #expect(setup.exercise(anchor: 0) == nil)
        setup.source = .anchor
        #expect(setup.exercise(anchor: 0) == nil)
        #expect(setup.exercise(anchor: 220) != nil)
        setup.source = .list
        setup.low = "200"
        setup.high = "240"
        setup.list = "200，220, 240"
        #expect(setup.exercise(anchor: 0) != nil)
        setup.list = "200, x, 240"
        #expect(setup.exercise(anchor: 0) == nil)
        setup.list = Array(repeating: "220", count: 33).joined(separator: ",")
        #expect(setup.exercise(anchor: 0) == nil)
        setup.source = .region
        setup.low = "250"
        #expect(setup.exercise(anchor: 0) == nil)
    }

    @Test func rejectInconsistentDerivedMetrics() throws {
        let trial: [String: Any] = [
            "outcome": "success", "coverage": 0.9, "sdCents": 2, "replayed": false,
            "targetHz": 220, "finalCents": -3, "meanAbsoluteCents": 4, "longestMs": 1200
        ]
        func valid(_ values: [String: Any]) throws -> Bool {
            let row: [String: Any] = [
                "id": UUID().uuidString, "date": 0, "mode": "delayed", "tolerance": 25,
                "holdMs": 1000, "trials": [values]
            ]
            let bytes = try JSONSerialization.data(withJSONObject: row)
            return try JSONDecoder().decode(VocalSummary.self, from: bytes).valid
        }
        #expect(try valid(trial))
        let invalid: [String: Any] = [
            "coverage": 0.1, "sdCents": -1, "replayed": true, "consistency": 0.5, "turnCents": 0,
            "meanAbsoluteCents": -2, "longestMs": 4501, "outcome": "failure", "targetHz": 64
        ]
        for (key, value) in invalid {
            var copy = trial
            copy[key] = value
            #expect(try !valid(copy))
        }
        for key in ["sdCents", "meanAbsoluteCents", "longestMs", "finalCents"] {
            #expect(try !valid(trial.filter { $0.key != key }))
        }
        var control = VocalSummary.Trial(outcome: .success, coverage: 0.9, changeCents: 100,
                                         consistency: 0.9, sdCents: 30)
        #expect(control.plausible && control.fits(.up))
        #expect(!control.fits(.arch))
        control.turnCents = 200
        #expect(control.fits(.arch))
        #expect(!control.fits(.up))
        control.consistency = 1.01
        #expect(!control.fits(.arch))
    }

    @Test func rejectLinkedSummaryFile() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        #expect(!VocalHistory(folder: root).failed)
        let other = root.appending(path: "unrelated.json")
        try Data("[]".utf8).write(to: other)
        try FileManager.default.createSymbolicLink(
            at: root.appending(path: "vocal-summaries-v1.json"), withDestinationURL: other
        )
        #expect(VocalHistory(folder: root).failed)
    }

    @Test func setupIsOptionalAndExcludedFromEveryReport() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let exercise = VocalRound.Exercise.matching(.list([440, 440, 442], low: 400, high: 500),
                                                     .twentyFive, .oneSecond, .guided)
        let session = VocalPractice(exercise: exercise, volume: 0.37)
        func listen(_ command: VocalRound.Effect?) throws {
            guard case let .play(id, _)? = command,
                  case let .wait(delay, _)? = session.playbackEnded(id),
                  case .listen? = session.guardElapsed(delay) else {
                throw ManualError.invalid
            }
        }
        try listen(session.start())
        session.noteInputRate(44_100)
        #expect(VocalSetupEvidence(completed: session) == nil)
        try listen(session.replay())
        session.noteInputRate(16_000)
        var detector = PitchMonitor()
        _ = detector.setForeground(true)
        guard case let .requestPermission(token)? = detector.requestStart() else { throw ManualError.invalid }
        _ = detector.receive(.permission(token, granted: true))
        _ = detector.receive(.started(token, sampleRate: 16_000))
        let silent = Array(repeating: Float.zero, count: 1600)
        for _ in 0..<51 {
            _ = detector.receive(.samples(token, silent))
            _ = session.accept(detector.trace)
        }
        #expect(session.confirmCompletion())
        session.noteInputRate(48_000)
        let plain = try #require(VocalSummary(session))
        #expect(plain.setupEvidence == nil)
        let saved = try #require(plain.includingSetup(from: session))
        let evidence = try #require(saved.setupEvidence)
        #expect(evidence.inputRates == [16_000] && evidence.appVolume == 0.37)
        #expect(evidence.targets == [440, 440, 442] && evidence.source == .list)
        #expect(saved.valid && saved.trials[0].replayed)
        for format in VocalReport.Format.allCases {
            let withSetup = try VocalReport([saved]).data(format)
            #expect(try VocalReport([plain]).data(format) == withSetup)
        }
        let store = VocalHistory(folder: folder)
        #expect(store.save(saved))
        #expect(store.save(saved))
        #expect(!store.save(plain))
        #expect(!store.delete(saved, reviewedAt: UUID()))
        let lease = try store.beginExport(reviewedAt: store.revision, rows: [saved])
        withExtendedLifetime(lease) {
            #expect(!store.delete(saved, reviewedAt: store.revision))
            #expect(!store.failed && store.visibleSummaries == [saved])
        }
        let reopened = VocalHistory(folder: folder)
        #expect(reopened.visibleSummaries == [saved])
        #expect(reopened.delete(saved, reviewedAt: reopened.revision))
        #expect(throws: (any Error).self) { try store.verifiedRows() }
        #expect(store.failed && store.visibleSummaries.isEmpty && store.summaries == [saved])
        #expect(try VocalHistory(folder: folder).verifiedRows().isEmpty)

        #expect(reopened.save(saved))
        let file = folder.appending(path: "vocal-summaries-v1.json")
        let corrupt = Data("invalid".utf8)
        try corrupt.write(to: file, options: .atomic)
        #expect(throws: (any Error).self) { try reopened.verifiedRows() }
        #expect(reopened.failed && reopened.visibleSummaries.isEmpty)
        #expect(try Data(contentsOf: file) == corrupt)

        let data = try JSONEncoder().encode(saved)
        let raw = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let changes: [String: Any] = ["version": 2, "targets": [400], "source": "anchor",
                                     "appVolume": -1, "inputRates": [8_000], "lowHz": 499]
        for (field, value) in changes {
            var object = raw
            var setup = try #require(raw["setupEvidence"] as? [String: Any])
            setup[field] = value
            object["setupEvidence"] = setup
            let altered = try JSONSerialization.data(withJSONObject: [object])
            try altered.write(to: folder.appending(path: "vocal-summaries-v1.json"))
            #expect(VocalHistory(folder: folder).failed)
        }
    }

    @Test func traceRetentionRequiresConsentAndForegroundCompletion() throws {
        let sessions = [false, true, true, true].map {
            VocalPractice(exercise: .control(.steady), volume: 0.35, retainDerivedTraces: $0)
        }
        for item in sessions { _ = item.start() }
        var monitor = PitchMonitor()
        _ = monitor.setForeground(true)
        guard case let .requestPermission(id)? = monitor.requestStart() else { throw ManualError.invalid }
        _ = monitor.receive(.permission(id, granted: true))
        _ = monitor.receive(.started(id, sampleRate: 16_000))
        for _ in 0..<51 {
            _ = monitor.receive(.samples(id, Array(repeating: 0, count: 1_600)))
            for item in sessions { _ = item.accept(monitor.trace) }
        }
        for item in sessions {
            #expect(item.phase == .finished && item.takeConfirmedTraces() == nil)
        }
        sessions[1].cancel()
        #expect(!sessions[1].confirmCompletion())
        #expect(sessions[1].takeConfirmedTraces() == nil)
        for index in [0, 2, 3] { #expect(sessions[index].confirmCompletion()) }
        sessions[2].discardTraces()
        for index in [0, 2] {
            #expect(sessions[index].takeConfirmedTraces() == nil)
            #expect(VocalSummary(sessions[index]) != nil)
        }
        let available = try #require(sessions[3].takeConfirmedTraces())
        #expect(available.count == 1 && !available[0].isEmpty && available[0].count <= 126)
        #expect(available[0].allSatisfy { $0.frequencyHz == nil })
        #expect(sessions[3].takeConfirmedTraces() == nil)
    }

    @Test func completedResponseDetailsStayOutOfSummariesAndReports() throws {
        let practice = VocalPractice(
            exercise: .matching(.fixed(440), .twentyFive, .oneSecond, .delayed), volume: 0.35
        )
        guard case let .play(reference, _)? = practice.start(),
              case let .wait(delay, _)? = practice.playbackEnded(reference),
              case .listen? = practice.guardElapsed(delay) else {
            Issue.record("Expected synthetic playback and guard before responding")
            return
        }
        let control = VocalPractice(exercise: .control(.steady), volume: 0.35)
        _ = control.start()
        var monitor = PitchMonitor()
        _ = monitor.setForeground(true)
        guard case let .requestPermission(token)? = monitor.requestStart() else {
            Issue.record("Expected synthetic input token")
            return
        }
        _ = monitor.receive(.permission(token, granted: true))
        _ = monitor.receive(.started(token, sampleRate: 16_000))
        // 44 complete cycles in 100 ms. No device input or playback.
        let block = (0..<1_600).map { Float(0.15 * sin(2 * Double.pi * 440 * Double($0) / 16_000)) }
        for _ in 0..<51 {
            _ = monitor.receive(.samples(token, block))
            _ = practice.accept(monitor.trace)
            _ = control.accept(monitor.trace)
        }
        #expect(practice.completed == nil)
        #expect(practice.confirmCompletion())
        guard case let .matching(_, _, score)? = practice.completed?.first else {
            Issue.record("Expected a completed matching response")
            return
        }
        #expect(score.initialCents != nil && score.reductionCents != nil)
        #expect(score.inTuneFraction != nil && score.qualifiedMs != nil)
        #expect(control.confirmCompletion())
        guard case let .control(metrics)? = control.completed?.first else {
            Issue.record("Expected a completed control response")
            return
        }
        #expect(metrics.startHz != nil)
        let steady = try #require(VocalSummary(control))
        let summary = try #require(VocalSummary(practice))
        let stored = try JSONEncoder().encode([summary, steady])
        let report = try VocalReport([summary, steady]).data(.json)
        for bytes in [stored, report] {
            let json = String(decoding: bytes, as: UTF8.self)
            #expect(json.contains("finalCents"))
            for key in ["initialCents", "inTuneFraction", "qualifiedMs", "reductionCents", "frames", "startHz"] {
                #expect(!json.contains(key))
            }
        }
    }

    @Test func completedSummariesStayLocalAndMalformedStorageFailsClosed() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let practice = VocalPractice(exercise: .control(.steady), volume: 0.35)
        #expect(VocalSummary(practice) == nil)
        let interrupted = VocalPractice(exercise: .control(.steady), volume: 0.35)
        _ = interrupted.start()
        _ = practice.start()
        var monitor = PitchMonitor()
        _ = monitor.setForeground(true)
        guard case let .requestPermission(token)? = monitor.requestStart() else {
            Issue.record("Expected a fresh permission token")
            return
        }
        _ = monitor.receive(.permission(token, granted: true))
        _ = monitor.receive(.started(token, sampleRate: 16_000))
        let silent = Array(repeating: Float.zero, count: 1600)
        for _ in 0..<51 {
            _ = monitor.receive(.samples(token, silent))
            _ = practice.accept(monitor.trace)
            _ = interrupted.accept(monitor.trace)
        }
        #expect(interrupted.phase == .finished)
        interrupted.cancel()
        #expect(!interrupted.confirmCompletion())
        #expect(VocalSummary(interrupted) == nil)
        #expect(VocalSummary(practice) == nil)
        #expect(practice.confirmCompletion())
        #expect(!practice.confirmCompletion())
        practice.cancel()
        let summary = try #require(VocalSummary(practice))
        #expect(summary.trials.first?.outcome == .unmeasurable)
        #expect(summary.successRate == nil)
        let encoded = try JSONEncoder().encode(summary)
        let payload = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let trials = try #require(payload["trials"] as? [[String: Any]])
        let trial = try #require(trials.first)
        #expect(Set(trial.keys) == ["outcome", "coverage", "replayed"])

        #expect(summary.measurable == 0)
        #expect(try VocalReport([summary]).sessions.first?.successRate == nil)
        let store = VocalHistory(folder: root)
        #expect(!store.failed && store.summaries.isEmpty)
        store.save(summary)
        store.save(summary)
        #expect(!store.failed)
        let reopened = VocalHistory(folder: root)
        #expect(reopened.summaries == [summary])
        #expect(try store.verifiedRows() == [summary])
        #expect(reopened.delete(summary, reviewedAt: reopened.revision))
        // Another writer committed a valid empty snapshot after review.
        #expect(try reopened.verifiedRows().isEmpty)
        #expect(throws: (any Error).self) { try store.verifiedRows() }
        #expect(VocalHistory(folder: root).summaries.isEmpty)
        let file = root.appending(path: "vocal-summaries-v1.json")
        var oversized = Data("[]".utf8)
        oversized.append(Data(repeating: 32, count: 262_144))
        try oversized.write(to: file)
        #expect(VocalHistory(folder: root).failed)
        let malformed = Data("unreadable".utf8)
        try malformed.write(to: file)
        #expect(throws: (any Error).self) { try store.verifiedRows() }
        #expect(!store.delete(summary, reviewedAt: store.revision))
        #expect(store.failed)
        let damaged = VocalHistory(folder: root)
        #expect(damaged.failed)
        damaged.save(summary)
        #expect(try Data(contentsOf: file) == malformed)
    }
}
