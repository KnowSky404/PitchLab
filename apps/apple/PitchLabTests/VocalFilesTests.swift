#if DEBUG && targetEnvironment(simulator)
import CryptoKit
import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct VocalFilesTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var voice: URL { root.appending(path: "voice") }
    private var archive: URL { root.appending(path: "manual").appending(path: VocalArchive.filename) }
    private func clean() { try? FileManager.default.removeItem(at: root) }

    private func sample(_ mode: VocalSummary.Mode = .guided, _ id: UUID = UUID(),
                        _ date: Int = 800_000_000) throws -> VocalSummary {
        if mode == .control {
            let json = """
            {"id":"\(id.uuidString)","date":\(date),"mode":"control","motion":"down",
            "trials":[{"outcome":"success","coverage":0.75,"changeCents":-110,
            "sdCents":37,"consistency":1,"replayed":false}]}
            """
            return try JSONDecoder().decode(VocalSummary.self, from: Data(json.utf8))
        }
        if mode == .unassisted {
            return try VocalReportTests().row(date: Double(date), id: id)
        }
        let replay = mode == .guided
        let json = """
        {"id":"\(id.uuidString)","date":\(date),"mode":"\(mode.rawValue)","holdMs":1000,"tolerance":25,
        "trials":[{"outcome":"success","coverage":0.86,"targetHz":220,"replayed":\(replay),
        "meanAbsoluteCents":10,"sdCents":5,"finalCents":-3,"longestMs":1500}]}
        """
        return try JSONDecoder().decode(VocalSummary.self, from: Data(json.utf8))
    }

    private func file(_ rows: [VocalSummary]) throws -> Data {
        try VocalFiles(.device, rows.map(VocalFileRow.init)).bytes()
    }

    @discardableResult private func restore(_ bytes: Data, _ history: HistoryStore, _ vocals: VocalHistory) throws -> Int {
        let plan = try VocalFileReview(.restore(bytes), history: history, vocals: vocals)
        #expect(try plan.confirm(grant: plan.id) == nil)
        return plan.additions
    }

    @Test func strictFourModeRoundTripPreservesUnknownMeasurementsAndSeparateProvenance() throws {
        defer { clean() }
        let original = VocalHistory(folder: root.appending(path: "original"))
        let source = HistoryStore(root: root.appending(path: "source"))
        let privateConditions = VocalConditions(device: "synthetic-private")
        let rows = try [VocalSummary.Mode.control, .guided, .delayed, .unassisted].map { try sample($0) }
        for row in rows { #expect(original.save(try #require(row.includingConditions(privateConditions)))) }
        let export = try VocalFileReview(.export(.device), history: source, vocals: original)
        let data = try #require(try export.confirm(grant: export.id)).bytes
        #expect(data == (try file(rows)))
        let json = String(decoding: data, as: UTF8.self)
        for key in ["synthetic-private", "trace", "setupEvidence", "retainedIndicators", "conditions", "audio", "answers"] {
            #expect(!json.contains(key))
        }
        #expect(throws: (any Error).self) { try FilesBackup.read(data) }
        let vocals = VocalHistory(folder: voice), history = HistoryStore(root: root)
        #expect(try restore(data, history, vocals) == 4)
        let saved = try Data(contentsOf: archive)
        #expect(try restore(data, history, vocals) == 0)
        #expect(try Data(contentsOf: archive) == saved)
        let reopened = HistoryStore(root: root)
        #expect(try reopened.manualRows().isEmpty)
        #expect(reopened.entries.isEmpty && vocals.summaries.isEmpty)
        #expect(try reopened.transferRows(.exchange).isEmpty)
        #expect(try reopened.fileSnapshot(includingAnswers: true, vocals: vocals).rows.isEmpty)
        let review = try VocalFileReview(.export(.restored), history: reopened, vocals: vocals)
        let portable = try #require(try review.confirm(grant: review.id)).bytes
        #expect(portable == saved)
        #expect(try VocalFiles.decode(portable).rows == export.file.rows)
        #expect(try VocalFiles.decode(portable).source == .restored)
        let assessment = try #require(review.file.rows.first { $0.mode == .unassisted })
        #expect(assessment.trials.count == 3 && assessment.trials[2].outcome == .unmeasurable)
        #expect(assessment.trials[2].finalCents == nil)
        #expect(try restore(portable, source, original) == 0)
        #expect(original.summaries.allSatisfy { $0.localConditions == privateConditions })
        #expect(!source.hasRestoredVocal)
    }

    @Test func noEvictionAt49And50OrMixedConflict() throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let native = try (1...50).map { _ in try sample() }
        for item in native { #expect(vocals.save(item)) }
        let rows = try (1...51).map { _ in try sample(.delayed) }
        #expect(try restore(file(Array(rows.prefix(49))), history, vocals) == 49)
        let previous = try Data(contentsOf: archive)
        #expect(throws: VocalFileIssue.capacity) { try restore(file(Array(rows.suffix(2))), history, vocals) }
        #expect(throws: ManualError.conflict) {
            try restore(file([rows[49], sample(.guided, rows[0].id)]), history, vocals)
        }
        #expect(throws: ManualError.conflict) {
            try restore(file([rows[49], sample(.delayed, native[0].id)]), history, vocals)
        }
        #expect(try Data(contentsOf: archive) == previous)
        #expect(try restore(file([rows[49], native[0]]), history, vocals) == 1)
        #expect(try restore(file([rows[49]]), history, vocals) == 0)
        #expect(throws: VocalFileIssue.capacity) { try file(rows) }
        #expect(try HistoryStore(root: root).restoredVocalRows(vocals: vocals).count == 50)
        #expect(VocalHistory(folder: voice).summaries == Array(native.reversed()))
    }

    @Test func oneShotGrantsExpireAndNeverBindToAnotherReview() throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let bytes = try file([sample()])
        func review() throws -> VocalFileReview { try VocalFileReview(.restore(bytes), history: history, vocals: vocals) }
        let old = try review()
        old.cancel()
        #expect(throws: VocalFileIssue.stale) { try old.confirm(grant: old.id) }
        #expect(throws: VocalFileIssue.consent) { try review().confirm(grant: old.id) }
        #expect(throws: VocalFileIssue.consent) { try review().confirm(grant: nil) }
        let scene = try review()
        history.suspend()
        #expect(throws: VocalFileIssue.stale) { try scene.confirm(grant: scene.id) }
        let account = try review()
        history.accountChanged()
        #expect(throws: VocalFileIssue.stale) { try account.confirm(grant: account.id) }
        let changed = try review()
        #expect(vocals.save(try sample(.control)))
        #expect(throws: VocalFileIssue.stale) { try changed.confirm(grant: changed.id) }
        let export = try VocalFileReview(.export(.device), history: history, vocals: vocals)
        #expect(throws: VocalFileIssue.consent) { try export.confirm(grant: nil) }
        #expect(throws: VocalFileIssue.stale) { try export.confirm(grant: export.id) }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
    }

    @Test func pickerPinsBothWritersAndRestoredIDCannotBeResaved() throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try sample(.guided)
        #expect(history.saveVocal(row, vocals: vocals))

        func whilePicking(_ source: VocalFiles.Source, _ category: ClearCategory) throws -> Data {
            let deletion = try history.reviewClear(category, vocals: vocals)
            let plan = try VocalFileReview(.export(source), history: history, vocals: vocals)
            let document = try #require(try plan.confirm(grant: plan.id))
            let other = try sample(.control)
            withExtendedLifetime(document) {
                #expect(throws: (any Error).self) { try history.reviewClear(category, vocals: vocals) }
                #expect(throws: (any Error).self) { try deletion.confirm(history: history, vocals: vocals) }
                #expect(!history.saveVocal(other, vocals: vocals))
                #expect(throws: (any Error).self) {
                    try VocalFileReview(.export(source), history: history, vocals: vocals)
                }
            }
            return document.bytes
        }

        let data = try whilePicking(.device, .vocal(.guided))
        #expect(vocals.summaries == [row])
        try history.reviewClear(.vocal(.guided), vocals: vocals).confirm(history: history, vocals: vocals)
        #expect(vocals.summaries.isEmpty)
        #expect(try restore(data, history, vocals) == 1)
        let saved = try Data(contentsOf: archive)
        #expect(!history.saveVocal(row, vocals: vocals))
        #expect(try whilePicking(.restored, .restoredVocal(.guided)) == saved)
        #expect(try Data(contentsOf: archive) == saved)
        let reopened = HistoryStore(root: root)
        let device = VocalHistory(folder: voice)
        #expect(!reopened.saveVocal(row, vocals: device))
        #expect(device.summaries.isEmpty && !device.failed)
        #expect(try reopened.restoredVocalRows(vocals: device).map(\.id) == [row.id])
        try reopened.reviewClear(.restoredVocal(.guided), vocals: device).confirm(history: reopened, vocals: device)
        #expect(reopened.saveVocal(row, vocals: device))
    }

    @Test func validDigestCannotAuthorizeImpossibleMeasurements() throws {
        // Encode independently of the validating writer, including a valid digest.
        func document(_ trial: VocalSummary.Trial, motion: VocalControl.Motion? = nil) throws -> Data {
            let id = "00000000-0000-4000-8000-000000000123"
            let fields = motion.map { #""id":"\#(id)","mode":"control","motion":"\#($0.rawValue)""# }
                ?? #""holdMs":1000,"id":"\#(id)","mode":"guided","tolerance":25"#
            let result = String(decoding: try FilesBackup.canonical(trial), as: UTF8.self)
            let row = #"{"date":800000000,\#(fields),"trials":[\#(result)]}"#
            let payload = #"{"format":"pitchlab-apple-vocal","rows":[\#(row)],"source":"device","version":1}"#
            let digest = SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
            return Data(#"{"payload":\#(payload),"sha256":"\#(digest)"}"#.utf8)
        }

        let observations = (0..<125).map {
            VocalResponseTrace.Observation(elapsedMs: Double($0 * 40), frequencyHz: 220)
        }
        let full = try VocalResponseTrace(observations)
        let sparse = try VocalResponseTrace(Array(observations.dropFirst(30)))
        let varied = try VocalResponseTrace((0..<125).map { index in
            let hz = 180.0 + Double((index / 11) * 12)
            return VocalResponseTrace.Observation(elapsedMs: Double(index * 40), frequencyHz: hz)
        })
        for motion in VocalControl.Motion.allCases {
            for window in [full, sparse, varied] {
                let trial = try VocalSummary.project(.control(VocalControl.evaluate(window, motion: motion)))
                let bytes = try document(trial, motion: motion)
                #expect(try VocalFiles.decode(bytes).rows.first?.trials == [trial])
            }
        }
        let impossible = VocalSummary.Trial(outcome: .unmeasurable, coverage: 0.99, sdCents: 10)
        #expect(throws: ManualError.invalid) { try VocalFiles.decode(document(impossible, motion: .down)) }
        var inconsistent = try sample(.control).trials[0]
        inconsistent.consistency = 0.9
        #expect(throws: ManualError.invalid) { try VocalFiles.decode(document(inconsistent, motion: .down)) }

        let constant = VocalSummary.Trial(outcome: .success, coverage: 1, changeCents: 100,
                                          consistency: 1, sdCents: 0)
        #expect(throws: ManualError.invalid) { try VocalFiles.decode(document(constant, motion: .up)) }
        let variedScore = try VocalMatching.evaluate(varied, targetHz: 220, tolerance: .twentyFive, hold: .oneSecond)
        let variedMatch = VocalSummary.project(.matching(targetHz: 220, replayed: false, metrics: variedScore))
        #expect(try VocalFiles.decode(document(variedMatch)).rows.first?.trials == [variedMatch])
        let metrics = try VocalMatching.evaluate(full, targetHz: 220, tolerance: .twentyFive, hold: .oneSecond)
        var match = VocalSummary.project(.matching(targetHz: 220, replayed: false, metrics: metrics))
        #expect(try VocalFiles.decode(document(match)).rows.first?.trials == [match])
        match.finalCents = 20
        #expect(throws: ManualError.invalid) { try VocalFiles.decode(document(match)) }
        match.finalCents = 0
        match.meanAbsoluteCents = 500
        #expect(throws: ManualError.invalid) { try VocalFiles.decode(document(match)) }
    }

    @Test func rejectCorruptOrInconsistentDocuments() throws {
        let row = try sample()
        let bytes = try file([row])
        let string = String(decoding: bytes, as: UTF8.self)
        for (field, replacement) in [
            ("\"version\":1", "\"version\":2"), ("\"version\":1", "\"version\":1,\"version\":1"),
            ("\"targetHz\":220", "\"targetHz\":0"), ("\"coverage\":0.86", "\"coverage\":0.87"),
            ("\"mode\":\"guided\"", "\"mode\":\"delayed\""), ("\"payload\":", "\"trace\":[],\"payload\":"),
            ("\"replayed\":true", "\"replayed\":1"), ("\"source\":\"device\"", "\"source\":\"provider\"")
        ] {
            let invalid = string.replacingOccurrences(of: field, with: replacement)
            #expect(invalid != string)
            #expect(throws: (any Error).self) { try VocalFiles.decode(Data(invalid.utf8)) }
        }
        #expect(throws: ManualError.invalid) { try file([row, row]) }
        #expect(throws: ManualError.tooLarge) { try VocalFiles.decode(Data(repeating: 32, count: VocalFiles.limit + 1)) }
        let changed = String(decoding: try JSONEncoder().encode(row), as: UTF8.self)
            .replacingOccurrences(of: "\"guided\"", with: "\"delayed\"")
        let invalid = try JSONDecoder().decode(VocalSummary.self, from: Data(changed.utf8))
        #expect(throws: ManualError.invalid) { try VocalFileRow(invalid) }
    }

    @Test(arguments: ["pending", "cache", "pause", "attempt", "manual", "exchange", "library", "sidecar"])
    func rejectCollisionsBeforeAndDuringPublication(_ kind: String) throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try sample()
        let score = try #require(HistoryEntry(id: row.id, completedAt: .now, mode: .practice, level: 1200, correct: 7))
        let bytes = try file([row])
        let manual = ManualArchive(root: root)
        history.afterFilePublication = {
            switch kind {
            case "pause":
                let pause = try #require(PracticePause(bytes: Data("1:\(row.id.uuidString):1200:1".utf8)))
                try history.practicePause.save(pause)
            case "attempt":
                let attempt = try VocalAttempt.parse("\(row.id.uuidString):1800000000:guided:incomplete:opened:0:0")
                try vocals.attempts.replace(nil, with: attempt)
            case "manual": try manual.replace([score])
            case "exchange": try manual.replaceExchange([ExchangeRow(apple: score)])
            case "library":
                let other = FilesLibrary(rows: [.init(score: score, answers: nil)])
                try other.bytes().write(to: archive.deletingLastPathComponent().appending(path: FilesLibrary.filename))
            default:
                let folder = root.appending(path: kind == "sidecar" ? "device-assessment-answers-v2" : kind + "-fixture")
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data("reserved".utf8).write(to: folder.appending(path: row.id.uuidString + ".json"))
            }
        }
        #expect(throws: (any Error).self) { try restore(bytes, history, vocals) }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
        #expect(throws: (any Error).self) { try restore(bytes, HistoryStore(root: root), vocals) }
    }

    @Test func rollbackPreservesPriorRowsAndPreventsReverseCollisions() throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        let row = try sample()
        try restore(file([row]), history, vocals)
        let previous = try Data(contentsOf: archive)
        let score = try #require(HistoryEntry(id: row.id, completedAt: .now, mode: .practice, level: 1200, correct: 3))
        #expect(throws: ManualError.conflict) { try history.validateManualIncoming([score]) }
        #expect(throws: ManualError.conflict) { try history.reviewAppleFile(ManualBackup.encode([score]), vocals: vocals) }
        let incoming = FilesLibrary(rows: [.init(score: score, answers: nil)])
        #expect(throws: ManualError.conflict) { try history.fileMerge(incoming, vocals: vocals) }
        history.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try restore(file([sample(.control)]), history, vocals) }
        #expect(try Data(contentsOf: archive) == previous)
        #expect(try history.restoredVocalRows(vocals: vocals).count == 1)
        history.afterFilePublication = nil
        try restore(file([sample(.unassisted)]), history, vocals)
        let current = try Data(contentsOf: archive)
        let remove = try history.reviewClear(.restoredVocal(.guided), vocals: vocals)
        #expect(remove.scope.removedScores == 1 && remove.scope.trials == 1)
        history.afterFilePublication = { throw ManualError.invalid }
        #expect(throws: ManualError.invalid) { try remove.confirm(history: history, vocals: vocals) }
        #expect(try Data(contentsOf: archive) == current)
        history.afterFilePublication = nil
        let device = try sample(.guided)
        #expect(vocals.save(device))
        let plan = try history.reviewClear(.restoredVocal(.guided), vocals: vocals)
        try plan.confirm(history: history, vocals: vocals)
        #expect(vocals.summaries == [device])
        let reopened = HistoryStore(root: root)
        #expect(try reopened.restoredVocalRows(vocals: vocals).map(\.mode) == [.unassisted])
        let last = try reopened.reviewClear(.restoredVocal(.unassisted), vocals: vocals)
        try last.confirm(history: reopened, vocals: vocals)
        #expect(!HistoryStore(root: root).hasRestoredVocal)
        #expect(!String(decoding: try Data(contentsOf: archive), as: UTF8.self).contains(row.id.uuidString))
    }

    @Test(arguments: ["before", "during", "link"])
    func independentReplacementIsNeverOverwrittenOrShownFromCache(_ when: String) throws {
        defer { clean() }
        let history = HistoryStore(root: root), vocals = VocalHistory(folder: voice)
        try restore(file([sample(.control)]), history, vocals)
        let plan = try VocalFileReview(.restore(file([sample()])), history: history, vocals: vocals)
        let other = try VocalFiles(.restored, [VocalFileRow(sample(.delayed))]).bytes()
        if when == "during" {
            history.afterFilePublication = { try other.write(to: archive, options: .atomic) }
        } else if when == "before" { try other.write(to: archive, options: .atomic) }
        else {
            let target = root.appending(path: "external")
            try other.write(to: target)
            try FileManager.default.removeItem(at: archive)
            try FileManager.default.createSymbolicLink(at: archive, withDestinationURL: target)
        }
        #expect(throws: (any Error).self) { try plan.confirm(grant: plan.id) }
        #expect(history.vocalArchiveFailed && !history.hasRestoredVocal)
        #expect(try Data(contentsOf: archive) == other)
        #expect(throws: (any Error).self) { try history.restoredVocalRows(vocals: vocals) }
    }
}
#endif
