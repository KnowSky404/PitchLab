import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct VocalTraceTests {
    private func round(_ exercise: VocalRound.Exercise) throws -> VocalPractice {
        let session = VocalPractice(exercise: exercise, volume: 0.35, retainDerivedTraces: true)
        var next = session.start()
        for trial in 0..<session.count {
            if case let .play(reference, _)? = next,
               case let .wait(delay, _)? = session.playbackEnded(reference) {
                next = session.guardElapsed(delay)
            }
            guard case .listen? = next else { throw ManualError.invalid }
            session.noteInputRate([16_000, 44_100, 48_000][trial])
            var monitor = PitchMonitor()
            _ = monitor.setForeground(true)
            guard case let .requestPermission(id)? = monitor.requestStart() else { throw ManualError.invalid }
            _ = monitor.receive(.permission(id, granted: true))
            _ = monitor.receive(.started(id, sampleRate: 16_000))
            let hz = [440.0, 330, 220][trial]
            let block = (0..<1_600).map { Float(0.15 * sin(2 * Double.pi * hz * Double($0) / 16_000)) }
            for _ in 0..<51 {
                _ = monitor.receive(.samples(id, block))
                if let action = session.accept(monitor.trace) {
                    next = action
                    break
                }
            }
            #expect(session.takeConfirmedTraces() == nil)
        }
        #expect(next == .close && session.confirmCompletion())
        return session
    }

    @Test func onlyConfirmedSavedTracesSurviveAndNeverEnterReports() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let plain = try round(.control(.steady))
        let assessment = try round(.matching(.fixed(440), .twentyFive, .oneSecond, .unassisted))
        let control = try #require(VocalSummary(plain))
        let summary = try #require(VocalSummary(assessment))
        #expect(control.traceEvidence == nil && summary.traceEvidence == nil)
        #expect(control.includingTraces(from: assessment) == nil)
        let configured = try #require(summary.includingSetup(from: assessment))
        #expect(configured.setupEvidence?.inputRates == [16_000, 44_100, 48_000])
        let saved = try #require(configured.includingTraces(from: assessment))
        let steady = try #require(control.includingTraces(from: plain))
        #expect(steady.setupEvidence == nil && steady.traceEvidence?.windows.count == 1)
        #expect(saved.traceEvidence?.windows.count == 3)
        #expect(summary.includingTraces(from: assessment) == nil)
        #if DEBUG && targetEnvironment(simulator)
        // The backup never turns a traced source into an untraced import.
        let portable = VocalHistory(folder: root.appending(path: "portable"))
        let owner = HistoryStore(root: root.appending(path: "history"))
        #expect(portable.save(saved))
        #expect(throws: VocalFileIssue.traced) {
            try VocalFileReview(.export(.device), history: owner, vocals: portable)
        }
        let collision = try VocalFiles(.device, [VocalFileRow(summary)]).bytes()
        #expect(throws: VocalFileIssue.traced) {
            try VocalFileReview(.restore(collision), history: owner, vocals: portable)
        }
        #expect(portable.save(control))
        let export = try VocalFileReview(.export(.device), history: owner, vocals: portable)
        #expect(export.excluded == 1 && export.file.rows.map(\.id) == [control.id])
        let data = try #require(try export.confirm(grant: export.id)).bytes
        #expect(!String(decoding: data, as: UTF8.self).contains(saved.id.uuidString))
        #expect(portable.summaries == [control, saved])
        #endif
        let store = VocalHistory(folder: root)
        #expect(store.save(steady))
        #expect(store.save(saved))
        let reopened = VocalHistory(folder: root)
        #expect(reopened.visibleSummaries == [saved, steady])
        for format in VocalReport.Format.allCases {
            let withoutEvidence = try VocalReport([summary, control]).data(format)
            #expect(try VocalReport(reopened.visibleSummaries).data(format) == withoutEvidence)
            if format == .markdown {
                #expect(String(decoding: withoutEvidence, as: UTF8.self).contains("Capture conditions and volume are omitted."))
            }
        }
        let scoped = VocalHistory(folder: root.appending(path: "isolated"))
        #expect(scoped.save(steady) && scoped.save(saved))
        let history = HistoryStore(root: root.appending(path: "direction"))
        let plan = try history.reviewClear(.vocal(.unassisted), vocals: scoped)
        #expect(plan.scope.traces == 1 && plan.scope.trials == 3 && plan.scope.conditions == 1)
        history.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try plan.confirm(history: history, vocals: scoped) }
        #expect(scoped.visibleSummaries == [saved, steady])
        history.afterFilePublication = nil
        let retry = try history.reviewClear(.vocal(.unassisted), vocals: scoped)
        try retry.confirm(history: history, vocals: scoped)
        #expect(VocalHistory(folder: root.appending(path: "isolated")).visibleSummaries == [steady])
        #expect(reopened.delete(saved, reviewedAt: reopened.revision))
        #expect(VocalHistory(folder: root).visibleSummaries == [steady])
        #expect(reopened.delete(steady, reviewedAt: reopened.revision))
        #expect(try VocalHistory(folder: root).verifiedRows().isEmpty)
    }

    @Test func scoredMeasurementsWithAndWithoutSavedWindows() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = try round(.matching(.fixed(440), .twentyFive, .oneSecond, .unassisted))
        let plain = try #require(VocalSummary(session))
        let configured = try #require(plain.includingSetup(from: session))
        #expect(plain.indicators == nil && configured.indicators == nil)
        let measured = try #require(configured.includingIndicators(from: session))
        #expect(measured.valid && measured.traceEvidence == nil)
        #expect(measured.withoutPrivateDetails == configured)
        let readings = try #require(measured.indicators?.readings)
        #expect(readings.count == 3)
        #expect(readings.map(\.qualifiedMs) == [1_000, nil, nil])
        let initial = try #require(readings.last?.initialCents)
        #expect(abs(initial + 1_200) < 5)
        let point = VocalComparison.Point(measured)
        #expect(point.initialErrors.count == 3 && point.initialErrors.last == abs(initial))
        #expect(point.qualificationTimes == [1_000] && point.directions.isEmpty)
        #expect(VocalComparison.Point(configured).initialErrors.isEmpty)
        let traced = try #require(plain.includingTraces(from: session))
        #expect(traced.indicators == measured.indicators && traced.retainedIndicators == nil)
        let history = VocalHistory(folder: root)
        #expect(history.save(measured))
        #expect(!history.save(traced))
        let fresh = VocalHistory(folder: root)
        #expect(try fresh.verifiedRows() == [measured])
        for format in VocalReport.Format.allCases {
            let original = try VocalReport([plain]).data(format)
            #expect(try VocalReport([measured]).data(format) == original)
            #expect(try VocalReport([traced]).data(format) == original)
        }
        #expect(fresh.delete(measured, reviewedAt: fresh.revision))
        #expect(VocalHistory(folder: root).visibleSummaries.isEmpty)
    }

    @Test func directionIsIndependentOfSuccessAndSilence() throws {
        let points: [VocalResponseTrace.Observation] = (0..<125).map { index in
            let bucket = index * 40 / 500
            return .init(elapsedMs: Double(index * 40), frequencyHz: bucket.isMultiple(of: 2) ? 220 : 260)
        }
        let irregular = try VocalControl.evaluate(VocalResponseTrace(points), motion: .up)
        let quiet = try VocalControl.evaluate(VocalResponseTrace([]), motion: .up)
        #expect(irregular.outcome == .failure && irregular.directionCorrect == true)
        let readings = VocalIndicators([.control(irregular), .control(quiet)]).readings
        #expect(readings[0].directionCorrect == true && !readings[1].hasValue)
        let session = try round(.control(.steady))
        let plain = try #require(VocalSummary(session))
        let saved = try #require(plain.includingIndicators(from: session))
        #expect(VocalComparison.Point(saved).directions == [true])
        #expect(VocalComparison.Point(plain).directions.isEmpty)
        #expect(plain.includingTraces(from: session)?.indicators == saved.indicators)
    }

    @Test func rejectUnsupportedAndContradictoryIndicators() throws {
        let session = try round(.matching(.fixed(440), .twentyFive, .oneSecond, .guided))
        let plain = try #require(VocalSummary(session))
        let saved = try #require(plain.includingIndicators(from: session))
        let bytes = try JSONEncoder().encode(saved)
        let raw = try #require(JSONSerialization.jsonObject(with: bytes) as? [String: Any])
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "vocal-summaries-v1.json")
        let good = ["initialCents": 0, "qualifiedMs": 1_000]
        // Five seconds entirely on target must qualify at one second.
        var continuous = raw
        var trials = try #require(raw["trials"] as? [[String: Any]])
        trials[0]["coverage"] = 1
        trials[0]["longestMs"] = 5_000
        continuous["trials"] = trials
        continuous["retainedIndicators"] = ["version": 1, "readings": [good]] as [String: Any]
        var outside = continuous
        outside["retainedIndicators"] = ["version": 1, "readings": [
            ["initialCents": 200, "qualifiedMs": 1_000]
        ]] as [String: Any]
        let outsideBytes = try JSONSerialization.data(withJSONObject: outside)
        #expect(try !JSONDecoder().decode(VocalSummary.self, from: outsideBytes).valid)
        try JSONSerialization.data(withJSONObject: [continuous]).write(to: file)
        let cached = VocalHistory(folder: folder)
        #expect(cached.visibleSummaries.count == 1)
        continuous["retainedIndicators"] = ["version": 1, "readings": [
            ["initialCents": 0, "qualifiedMs": 5_000]
        ]] as [String: Any]
        let impossible = try JSONSerialization.data(withJSONObject: [continuous])
        try impossible.write(to: file)
        #expect(throws: (any Error).self) { try cached.verifiedRows() }
        #expect(cached.visibleSummaries.isEmpty)
        let contradicted = VocalHistory(folder: folder)
        #expect(contradicted.failed && !contradicted.save(plain))
        #expect(try Data(contentsOf: file) == impossible)
        let invalid: [[String: Any]] = [
            ["version": 2, "readings": [good]], ["version": 1, "readings": [good, good]],
            ["version": 1, "readings": [["directionCorrect": true]]],
            ["version": 1, "readings": [["initialCents": 0]]],
            ["version": 1, "readings": [["initialCents": -9_000, "qualifiedMs": 1_000]]],
            ["version": 1, "readings": [["initialCents": 0, "qualifiedMs": 1_000.5]]],
            ["version": 1, "readings": [["initialCents": 0, "qualifiedMs": 999]]],
            ["version": 1, "readings": [["initialCents": 0, "qualifiedMs": 5_001]]]
        ]
        for broken in invalid {
            var row = raw
            row["retainedIndicators"] = broken
            let data = try JSONSerialization.data(withJSONObject: [row])
            try data.write(to: file)
            let store = VocalHistory(folder: folder)
            #expect(store.failed && store.visibleSummaries.isEmpty && !store.save(plain))
            #expect(try Data(contentsOf: file) == data)
        }
    }

    @Test func qualificationAtResponseBoundaryConstrainsFinalPitch() throws {
        func valid(final: Double, longest: Int) throws -> Bool {
            let trial: [String: Any] = ["outcome": "success", "coverage": 0.8, "replayed": false,
                "sdCents": 40, "meanAbsoluteCents": 30, "finalCents": final,
                "targetHz": 440, "longestMs": longest]
            let evidence: [String: Any] = ["version": 1,
                "readings": [["initialCents": 70, "qualifiedMs": 4_000]]]
            let row: [String: Any] = ["id": UUID().uuidString, "date": 0, "mode": "guided",
                "holdMs": 1_000, "tolerance": 25, "trials": [trial], "retainedIndicators": evidence]
            return try JSONDecoder().decode(VocalSummary.self,
                from: JSONSerialization.data(withJSONObject: row)).valid
        }
        #expect(try valid(final: 25, longest: 2_000))
        #expect(try !valid(final: 200, longest: 2_000))
        #expect(try valid(final: 200, longest: 1_500))
    }

    @Test func stableWindowsAndTurnBoundariesRespectObservedEvidence() throws {
        let trial: [String: Any] = ["coverage": 0.8, "sdCents": 30, "targetHz": 440, "replayed": false,
                                    "outcome": "failure", "meanAbsoluteCents": 32, "longestMs": 400]
        let row: [String: Any] = ["id": UUID().uuidString, "date": 0, "mode": "guided",
                                  "holdMs": 1_000, "tolerance": 25, "trials": [trial]]
        let summary = try JSONDecoder().decode(VocalSummary.self, from: JSONSerialization.data(withJSONObject: row))
        #expect(summary.valid) // A legacy summary carries no indicator contract.
        let missing = try JSONDecoder().decode(VocalIndicators.Reading.self, from: Data("{}".utf8))
        #expect(!missing.fits(summary.trials[0], in: summary))
        for sign in [1.0, -1.0] {
            let motion: VocalControl.Motion = sign == 1 ? .arch : .dip
            var turn = VocalSummary.Trial(outcome: .failure, coverage: 1, changeCents: -8 * sign,
                                          turnCents: 80 * sign, consistency: 0.5, sdCents: 30)
            #expect(turn.fits(motion, observedDirection: true))
            #expect(!turn.fits(motion, observedDirection: false))
            turn.turnCents = 80.0.nextDown * sign
            #expect(!turn.fits(motion, observedDirection: true))
            turn.turnCents = 88 * sign
            turn.changeCents = 8 * sign
            #expect(turn.fits(motion, observedDirection: false))
            #expect(turn.fits(motion, observedDirection: true))
        }
    }

    @Test func boundedLargeHistoryAndOlderReaderProtection() throws {
        let session = try round(.matching(.fixed(440), .twentyFive, .oneSecond, .unassisted))
        let saved = try #require(VocalSummary(session)?.includingTraces(from: session))
        let encoded = try JSONEncoder().encode(saved)
        let row = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let many = (0..<50).map { _ in
            var copy = row
            copy["id"] = UUID().uuidString
            return copy
        }
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "vocal-summaries-v1.json")
        let bytes = try JSONSerialization.data(withJSONObject: many)
        try #require(bytes.count > 262_144 && bytes.count < 1_310_720)
        try bytes.write(to: file, options: .atomic)
        let store = VocalHistory(folder: root)
        let last = try #require(store.visibleSummaries.last)
        #expect(store.save(saved))
        let reopened = VocalHistory(folder: root)
        #expect(reopened.visibleSummaries.count == 50)
        #expect(reopened.visibleSummaries.first == saved)
        #expect(!reopened.visibleSummaries.contains(last))

        var future = row
        future["futureField"] = true
        let newer = try JSONSerialization.data(withJSONObject: [future])
        try newer.write(to: file, options: .atomic)
        let olderReader = VocalHistory(folder: root)
        #expect(olderReader.visibleSummaries == [saved])
        #expect(!olderReader.delete(saved, reviewedAt: olderReader.revision))
        #expect(try Data(contentsOf: file) == newer)

        let beyondLimit = bytes + Data(repeating: 32, count: 1_310_721 - bytes.count)
        try beyondLimit.write(to: file, options: .atomic)
        let oversized = VocalHistory(folder: root)
        #expect(oversized.failed && !oversized.save(saved))
        #expect(try Data(contentsOf: file) == beyondLimit)
    }

    @Test func wrongVersionBrokenTimingAndChangedPitchBlockMutation() throws {
        let session = try round(.control(.steady))
        let saved = try #require(VocalSummary(session)?.includingTraces(from: session))
        let encoded = try JSONEncoder().encode(saved)
        let row = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let valid = try #require(row["traceEvidence"] as? [String: Any])
        var altered = try #require(valid["windows"] as? [[[String: Any]]])
        altered[0][5]["hz"] = 220
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "vocal-summaries-v1.json")
        let changes: [(String, Any)] = [("version", 2), ("windows", altered),
                             ("windows", [] as [Int]), ("windows", [[["ms": 5_000]]]),
                             ("windows", [[["ms": 0.5]]]), ("windows", [[["ms": 0], ["ms": 0]]])]
        for (key, value) in changes {
            var source = row
            var evidence = valid
            evidence[key] = value
            source["traceEvidence"] = evidence
            let invalid = try JSONSerialization.data(withJSONObject: [source])
            try invalid.write(to: file, options: .atomic)
            let history = VocalHistory(folder: root)
            #expect(history.failed && history.visibleSummaries.isEmpty)
            #expect(!history.save(saved))
            #expect(try Data(contentsOf: file) == invalid)
        }
    }
}
