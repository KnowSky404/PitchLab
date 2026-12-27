import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct FixedEvidenceTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var manual: URL { root.appending(path: "manual") }
    private var restored: URL { manual.appending(path: DirectionExchange.Archive.restored.filename) }

    private func read(_ store: HistoryStore, _ filter: HistoryStore.EvidenceFilter) throws -> FixedEvidence {
        try store.fixedEvidence(filter, calendar: .current, stamp: #require(store.evidenceStamp))
    }

    private func source(_ id: String) throws -> ExchangeRow {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures/web-fixed-v1.txt")
        let text = try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .newlines)
        return try ExchangeRow(webSource: text.replacingOccurrences(of: "web-fixed-0", with: id))
    }

    @Test func percentagesMatchWebAtBinaryTies() {
        #expect(FixedEvidence.percentage(9.0 / 80) == "11.3%")
        #expect(FixedEvidence.percentage(19.0 / 80) == "23.8%")
        #expect(FixedEvidence.percentage(1) == "100.0%")
    }

    @Test func canonicalWebGroupsKeepTheirSourcesAndAllRows() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: manual, withIntermediateDirectories: true)
        let six = try (1...6).map { try source("web-\($0)") }
        try DirectionExchange.encode(six, archive: .restored).write(to: restored)
        let mixed = manual.appending(path: WebSessionFile.name)
        try WebSessionFile.encode([.direction(try source("different"))]).write(to: mixed)
        let store = HistoryStore(root: root)
        let result = try read(store, .web(.init()))
        #expect(result.groups.count == 2)
        let all = try #require(result.groups.first)
        #expect(all.id.source == .webDirection && all.correct == 60 && all.answered == 120 && all.sessions == 6)
        #expect(all.id.level == 100 && all.id.volumePercent == 35 && all.id.minHz == 110 && all.id.maxHz == 880)
        #expect(abs(all.estimate.low - 0.411937137430229) < 1e-12)
        let one = try #require(result.groups.last)
        #expect(one.id.source == .webSessions && one.sessions == 1 && one.correct == 10 && one.answered == 20)
        #expect(abs(one.estimate.high - 0.7007050855701801) < 1e-12)
        for filter in [RestoredFilters(mode: .practice), .init(exercise: .matching), .init(difficulty: "25"),
                       .init(from: Date(timeIntervalSince1970: 1_900_000_000)), .init(webProtocol: .noWebID)] {
            #expect(try read(store, .web(filter)).groups.isEmpty)
        }
        #expect(try read(store, .device(.init())).groups.isEmpty)
        try WebSessionFile.encode([.direction(six[0])]).write(to: mixed, options: .atomic)
        #expect(throws: (any Error).self) { try read(store, .web(.init())) }
        #expect(store.restoreError && store.evidenceStamp == nil)
        #expect(HistoryStore(root: root).evidenceStamp == nil)
    }

    @Test func changedWebConditionsAreSeparateAndAccountOverlapBlocksTheRead() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: manual, withIntermediateDirectories: true)
        let first = try source("synthetic")
        let other = try source("other").source.replacingOccurrences(of: #""minHz":110"#, with: #""minHz":100"#)
        let quieter = try source("quieter").source.replacingOccurrences(
            of: #""volume":35,"gain":0.05600000000000001"#, with: #""volume":25,"gain":0.04"#)
        let rows = try [first, ExchangeRow(webSource: other), ExchangeRow(webSource: quieter)]
        try DirectionExchange.encode(rows, archive: .restored).write(to: restored)
        let store = HistoryStore(root: root)
        let result = try read(store, .web(.init()))
        #expect(result.groups.count == 3)
        #expect(result.groups.allSatisfy { $0.answered == 20 && $0.correct == 10 })
        let directory = root.appending(path: "pending-synthetic")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data().write(to: directory.appending(path: "synthetic.json"))
        #expect(throws: (any Error).self) { try read(store, .web(.init())) }
    }

    @Test func deviceRequiresOriginalRetainedEvidenceAndFreshScope() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let initial = try #require(store.evidenceStamp)
        for (level, volume, keep) in [(100, 0.35, true), (100, 0.35, true), (100, 0.4, true),
                                       (50, 0.35, true), (100, 0.35, false)] {
            let (round, signal) = try PracticePlaybackTests.completed(
                level: level, volume: volume, mode: .assessment, scope: keep ? store.answerScope : nil)
            #expect(store.record(round, id: signal.id, playback: signal))
        }
        #expect(throws: (any Error).self) {
            try store.fixedEvidence(.device(.init()), calendar: .current, stamp: initial)
        }
        let result = try read(store, .device(.init()))
        #expect(result.groups.count == 3 && result.excluded == 1)
        let two = try #require(result.groups.first { $0.sessions == 2 })
        #expect(two.id.source == .device && two.correct == 20 && two.answered == 40)
        #expect(try read(store, .device(.init(difficulty: .cents(50)))).groups.count == 1)
        for selection in [HistorySelection(mode: .practice), .init(status: .invalid), .init(source: .webExchange),
                          .init(webProtocol: .direction), .init(exercise: .control)] {
            #expect(try read(store, .device(selection)).groups.isEmpty)
        }
        let prior = store.evidenceStamp
        store.suspend()
        #expect(prior != store.evidenceStamp)
        let reopened = HistoryStore(root: root)
        let vocals = VocalHistory(folder: root.appending(path: "vocals"))
        let preview = try reopened.reviewClear(.direction(.device, .assessment, detailsOnly: true), vocals: vocals)
        let before = reopened.evidenceStamp
        try preview.confirm(history: reopened, vocals: vocals)
        #expect(reopened.evidenceStamp != before)
        let cleared = try read(reopened, .device(.init()))
        #expect(cleared.groups.isEmpty && cleared.excluded == 5 && reopened.entries.count == 5)
    }

    @Test func validOutOfBandReplacementCannotBypassSourceIsolation() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        for target in ["exchange", "files", "restored"] {
            let location = root.appending(path: target)
            let folder = location.appending(path: "manual")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let store = HistoryStore(root: location)
            let (round, signal) = try PracticePlaybackTests.completed(mode: .assessment, scope: store.answerScope)
            #expect(store.record(round, id: signal.id, playback: signal))
            let entry = try #require(store.entries.first)
            let stamp = try #require(store.evidenceStamp)
            #expect(try read(store, .device(.init())).groups.count == 1)
            let overlap = try source(entry.id.uuidString)
            switch target {
            case "exchange":
                try ManualArchive(root: location).replaceExchange([overlap])
            case "files":
                let file = FilesLibrary(rows: [.init(score: entry, answers: nil)])
                try file.bytes().write(to: folder.appending(path: FilesLibrary.filename))
            default:
                try DirectionExchange.encode([overlap], archive: .restored)
                    .write(to: folder.appending(path: DirectionExchange.Archive.restored.filename))
            }
            #expect(stamp == store.evidenceStamp)
            #expect(throws: (any Error).self) {
                try store.fixedEvidence(.device(.init()), calendar: .current, stamp: stamp)
            }
        }
    }

    @Test func simulatedCorruptAndConflictingReceiptsFailClosed() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let (round, signal) = try PracticePlaybackTests.completed(mode: .assessment, scope: store.answerScope)
        #expect(store.record(round, id: signal.id, playback: signal))
        let folder = PracticeDetailFolder(url: root.appending(path: "device-assessment-answers-v2"))
        let path = folder.file(signal.id)
        let bytes = try Data(contentsOf: path)
        let simulated = String(decoding: bytes, as: UTF8.self).replacingOccurrences(
            of: "apple-pitch-direction-assessment-v1", with: "apple-pitch-direction-assessment-v1-simulated")
        try Data(simulated.utf8).write(to: path)
        #expect(try read(store, .device(.init())).groups.isEmpty)
        try Data(bytes.dropLast()).write(to: path)
        #expect(throws: (any Error).self) { try read(store, .device(.init())) }
        try bytes.write(to: path)
        let score = root.appending(path: "device").appending(path: path.lastPathComponent)
        try Data("{}".utf8).write(to: score)
        #expect(throws: (any Error).self) { try read(store, .device(.init())) }
    }
}
