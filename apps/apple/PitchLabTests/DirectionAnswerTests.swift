import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct DirectionAnswerTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)

    @Test(arguments: DirectionMode.allCases)
    func permissionIsSpecificToOneModeDeviceAndRound(_ mode: DirectionMode) throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let scope = try #require(store.answerScope)
        let other: DirectionMode = mode == .practice ? .assessment : .practice
        let cases = [
            try PracticePlaybackTests.completed(mode: mode),
            try PracticePlaybackTests.completed(mode: mode, scope: scope, authorizedMode: other),
            try PracticePlaybackTests.completed(omitFirst: true, mode: mode, scope: scope),
            try PracticePlaybackTests.completed(mode: mode, scope: UUID()),
            try PracticePlaybackTests.completed(scope: scope, interrupt: true),
            try PracticePlaybackTests.completed(replayVolume: 0.5, scope: scope)
        ]
        for (round, signal) in cases {
            #expect(store.record(round, id: signal.id, playback: signal))
        }
        let (round, signal) = try PracticePlaybackTests.completed(mode: mode, scope: scope)
        #expect(store.record(round, id: UUID(), playback: signal))
        var cancelled = signal
        cancelled.revoke()
        #expect(store.record(round, id: signal.id, playback: cancelled))
        // Repeated delivery must not attach a new permission to a prior score.
        #expect(store.record(round, id: signal.id, playback: signal))
        let (late, stale) = try PracticePlaybackTests.completed(mode: mode, scope: scope)
        store.accountChanged()
        #expect(store.answerScope != scope)
        #expect(store.record(late, id: stale.id, playback: stale))
        let (pending, active) = try PracticePlaybackTests.completed(mode: mode, scope: store.answerScope)
        store.suspend()
        #expect(store.record(pending, id: active.id, playback: active))
        let reopened = HistoryStore(root: root)
        #expect(reopened.entries.count == cases.count + 4)
        #expect(reopened.entries.allSatisfy { reopened.deviceAnswers($0) == nil })
        for folder in ["device-assessment-answers-v2", "device-practice-details-v1"] {
            #expect(!FileManager.default.fileExists(atPath: root.appending(path: folder).path))
        }
    }

    @Test func assessmentRequiresACompleteBoundReceiptAndNeverEntersPracticeOrExchange() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let store = HistoryStore(root: root)
        let folder = PracticeDetailFolder(url: root.appending(path: "device-assessment-answers-v2"))
        try FileManager.default.createDirectory(at: folder.url, withIntermediateDirectories: true)
        let stage = folder.url.appending(path: ".pending-answers-v2")
        try Data("partial".utf8).write(to: stage)
        let (round, signal) = try PracticePlaybackTests.completed(mode: .assessment, scope: store.answerScope)
        #expect(store.record(round, id: signal.id, playback: signal))
        #expect(!FileManager.default.fileExists(atPath: stage.path))
        let reopened = HistoryStore(root: root)
        let row = try #require(reopened.entries.first)
        let answers = try #require(reopened.deviceAnswers(row))
        #expect(answers.map(\.id) == Array(1...20))
        #expect(answers.allSatisfy { $0.response == .higher && $0.replays == 0 })
        #expect(answers.count(where: \.correct) == row.correct)
        #expect(reopened.devicePracticeTrials(row) == nil)
        #expect(reopened.clearDevicePracticeDetails() == .none)
        let projection = try ExchangeRow(apple: row)
        #expect(try reopened.transferRows(.apple) == [projection])
        let path = folder.file(row.id)
        let valid = try Data(contentsOf: path)
        let original = String(decoding: valid, as: UTF8.self)
        for (key, corrupt) in [
            ("2\n", "3\n"), ("2\n{", "2\n{\"unexpected\":0,"),
            ("\"id\":1,", "\"id\":2,"), (row.id.uuidString, UUID().uuidString),
            ("\"replays\":0", "\"replays\":1"), ("\"gain\":0.04", "\"gain\":0.05"),
            ("assessment-v1", "practice-v1"), ("\"response\":\"higher\"", "\"response\":\"lower\"")
        ] {
            var changed = original
            let range = try #require(changed.range(of: key))
            changed.replaceSubrange(range, with: corrupt)
            try Data(changed.utf8).write(to: path)
            #expect(reopened.deviceAnswers(row) == nil)
            #expect(reopened.entries == [row])
        }
        try valid.write(to: path)
        #expect(reopened.deviceAnswers(row)?.count == 20)
        #expect(try reopened.transferRows(.apple) == [projection])
    }
}
