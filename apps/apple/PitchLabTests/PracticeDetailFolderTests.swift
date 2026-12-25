import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct PracticeDetailFolderTests {
    @MainActor
    @Test func nativeCompletionCreatesDetailsAndReopeningKeepsSummaryIndependent() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let history = HistoryStore(root: root)
        let round = try complete()
        #expect(history.record(round, id: id))
        let reopened = HistoryStore(root: root)
        let entry = try #require(reopened.entries.first)
        let detail = try #require(reopened.devicePracticeTrials(entry))
        #expect(detail.map(\.id) == Array(1...10))
        #expect(detail.count(where: \.correct) == entry.correct)
        #expect(detail.first?.replays == 1)
        let exchange = try reopened.transferRows(.apple)
        let expectedExchange = try ExchangeRow(apple: entry)
        #expect(exchange == [expectedExchange])
        let valid = try Data(contentsOf: detailFolder(root).file(id))

        try Data("bad detail".utf8).write(to: detailFolder(root).file(id))
        let afterCorruption = HistoryStore(root: root)
        #expect(afterCorruption.entries == [entry])
        #expect(afterCorruption.devicePracticeTrials(entry) == nil)
        #expect(!afterCorruption.storageError)

        let unbacked = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: unbacked) }
        let copied = HistoryStore(root: unbacked)
        try copied.importManual([entry], expected: [])
        try FileManager.default.createDirectory(at: detailFolder(unbacked).url, withIntermediateDirectories: true)
        try valid.write(to: detailFolder(unbacked).file(id))
        #expect(copied.devicePracticeTrials(entry) == nil)
    }

    @MainActor
    @Test func sidecarFailureDoesNotAffectRecordAndAssessmentNeverCreatesDetail() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: detailFolder(root).url)
        let history = HistoryStore(root: root)
        #expect(history.record(try complete(), id: UUID()))
        #expect(history.record(try complete(.assessment), id: UUID()))
        #expect(history.entries.count == 2)
        #expect(!history.storageError)
        #expect(history.entries.allSatisfy { history.devicePracticeTrials($0) == nil })
    }

    @MainActor
    @Test func malformedDirectoryAndSymlinkAreNeverPrunedOrFollowed() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let manager = FileManager.default
        let detail = detailFolder(root)
        let malformed = detail.file(UUID())
        let inside = malformed.appending(path: "keep.txt")
        let target = root.appending(path: "elsewhere.txt")
        let link = detail.file(UUID())
        let marker = Data("unchanged".utf8)
        try manager.createDirectory(at: malformed, withIntermediateDirectories: true)
        try marker.write(to: inside)
        try marker.write(to: target)
        let history = HistoryStore(root: root)
        let round = try complete()
        #expect(history.record(round, id: UUID()))
        #expect(history.entries.count == 1)
        let first = try #require(history.entries.first)
        #expect(history.devicePracticeTrials(first) == nil)
        #expect(try Data(contentsOf: inside) == marker)

        try manager.removeItem(at: malformed) // Only remove the test's own known fixture.
        try manager.createSymbolicLink(at: link, withDestinationURL: target)
        #expect(history.record(round, id: UUID()))
        #expect(history.entries.count == 2)
        #expect(history.entries.allSatisfy { history.devicePracticeTrials($0) == nil })
        #expect(try link.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
        #expect(try Data(contentsOf: target) == marker)
    }

    @MainActor
    @Test func clearRemovesOnlySidecarsAndIgnoresOtherHistory() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let details = detailFolder(root)
        #expect(details.clear() == .none)
        let history = HistoryStore(root: root)
        let round = try complete()
        #expect(history.record(round, id: UUID()))
        let entry = try #require(history.entries.first)
        #expect(history.devicePracticeTrials(entry)?.count == 10)
        let external = root.appending(path: "export.json")
        let marker = Data("do not change".utf8)
        try marker.write(to: external)
        let summary = HistoryFolder(url: root.appending(path: "device")).file(entry.id)
        let originalSummary = try Data(contentsOf: summary)
        #expect(history.clearDevicePracticeDetails() == .cleared)
        #expect(history.clearDevicePracticeDetails() == .none)
        #expect(history.entries == [entry])
        #expect(history.devicePracticeTrials(entry) == nil)
        #expect(try Data(contentsOf: summary) == originalSummary)
        #expect(try Data(contentsOf: external) == marker)
        #expect(history.record(round, id: UUID()))
        #expect(history.entries.count == 2)
        #expect(history.entries.count { history.devicePracticeTrials($0) != nil } == 1)
    }

    @MainActor
    @Test func clearAbortsBeforeTouchingAnyFileWhenNamespaceIsMalformed() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let history = HistoryStore(root: root)
        #expect(history.record(try complete(), id: UUID()))
        let entry = try #require(history.entries.first)
        let details = detailFolder(root)
        let normal = details.file(entry.id)
        let original = try Data(contentsOf: normal)
        let bad = details.file(UUID())
        let manager = FileManager.default
        try manager.createDirectory(at: bad, withIntermediateDirectories: false)
        let marker = bad.appending(path: "do-not-remove")
        try original.write(to: marker)
        #expect(details.clear() == .incomplete)
        #expect(try Data(contentsOf: normal) == original)
        #expect(try Data(contentsOf: marker) == original)

        try manager.removeItem(at: bad)
        try manager.createSymbolicLink(at: bad, withDestinationURL: normal)
        #expect(details.clear() == .incomplete)
        #expect(try Data(contentsOf: normal) == original)
        #expect(try bad.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
        try manager.removeItem(at: bad)
        let unknown = details.url.appending(path: "unrecognized.json")
        try original.write(to: unknown)
        #expect(details.clear() == .incomplete)
        #expect(try Data(contentsOf: unknown) == original)
        #expect(try Data(contentsOf: normal) == original)
    }

    @MainActor
    @Test func clearNeverReportsSuccessForFailedOrUnverifiedRemoval() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let history = HistoryStore(root: root)
        let round = try complete()
        #expect(history.record(round, id: UUID()))
        #expect(history.record(round, id: UUID()))
        let details = detailFolder(root)
        #expect(details.clear(remove: { _ in }) == .incomplete)
        var calls = 0
        let outcome = details.clear { file in
            calls += 1
            if calls == 2 { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.removeItem(at: file)
        }
        #expect(outcome == .incomplete)
        #expect(calls == 2)
        #expect(history.entries.count == 2)
        #expect(history.entries.count { history.devicePracticeTrials($0) != nil } == 1)
    }

    @MainActor
    @Test func retentionRetiresOldDetailsButKeepsEveryScore() throws {
        let root = temporaryRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let round = try complete()
        let history = HistoryStore(root: root)
        let dates = Date(timeIntervalSince1970: 1_800_000_000)
        let ids = (0...PracticeDetailFolder.limit).map { _ in UUID() }
        for (index, id) in ids.enumerated() {
            #expect(history.record(round, id: id, at: dates.addingTimeInterval(Double(index))))
        }
        #expect(history.entries.count == PracticeDetailFolder.limit + 1)
        let files = try FileManager.default.contentsOfDirectory(atPath: detailFolder(root).url.path)
        #expect(files.count == PracticeDetailFolder.limit)
        let earliest = try #require(history.entries.last)
        #expect(earliest.id == ids.first)
        #expect(history.devicePracticeTrials(earliest) == nil)
        #expect(history.entries.dropLast().allSatisfy { history.devicePracticeTrials($0)?.count == 10 })
    }

    private func temporaryRoot() -> URL { FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
    private func detailFolder(_ root: URL) -> PracticeDetailFolder {
        PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
    }

    private func complete(_ mode: DirectionMode = .practice) throws -> DirectionRound {
        var round = try DirectionRound(mode: mode, level: 100) { 0.4 }
        for index in 0..<round.trialCount {
            let started = round.play()
            let first = try #require(started)
            round.finish(token: first, success: true, now: 100)
            if index == 0 && mode == .practice {
                let restarted = round.play()
                let replay = try #require(restarted)
                round.finish(token: replay, success: true, now: 100)
            }
            round.answer(.higher, now: 145)
            round.next()
        }
        return round
    }
}
