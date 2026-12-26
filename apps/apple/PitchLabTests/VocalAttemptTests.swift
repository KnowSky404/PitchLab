import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor
struct VocalAttemptTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var log: VocalAttempts { VocalHistory(folder: root).attempts }
    private var folder: URL { root.appending(path: "vocal-attempts") }
    private var file: URL { folder.appending(path: "progress") }
    private func clean() { try? FileManager.default.removeItem(at: root) }

    private func control() -> VocalPractice {
        VocalPractice(exercise: .control(.up), volume: 0.37, unfinished: log)
    }

    private func matching(_ policy: VocalRound.Feedback) -> VocalPractice {
        VocalPractice(exercise: .matching(.fixed(493.88), .twentyFive, .oneSecond, policy),
                      volume: 0.37, retainDerivedTraces: true, unfinished: log)
    }

    private func listen(_ session: VocalPractice, _ effect: VocalRound.Effect?) throws {
        guard case let .play(id, _)? = effect else { throw ManualError.invalid }
        session.inputOpened()
        guard case .wait? = session.playbackEnded(id), case .listen? = session.guardElapsed(id) else {
            throw ManualError.invalid
        }
        session.inputOpened()
    }

    private func respond(_ session: VocalPractice) throws -> VocalRound.Effect {
        var monitor = PitchMonitor()
        _ = monitor.setForeground(true)
        guard case let .requestPermission(token)? = monitor.requestStart() else { throw ManualError.invalid }
        _ = monitor.receive(.permission(token, granted: true))
        _ = monitor.receive(.started(token, sampleRate: 16_000))
        let silent = Array(repeating: Float.zero, count: 1600)
        for _ in 0..<51 {
            _ = monitor.receive(.samples(token, silent))
            if let effect = session.accept(monitor.trace) { return effect }
        }
        throw ManualError.invalid
    }

    @Test func noPermissionNoInputAndDefaultOffLeaveNoMarker() throws {
        defer { clean() }
        let denied = control()
        denied.finishCheckpoint(interrupted: false, foreground: true)
        let failed = control()
        _ = failed.start()
        failed.finishCheckpoint(interrupted: true, foreground: true)
        failed.inputOpened()
        let off = VocalPractice(exercise: .control(.steady), volume: 0.35, retainDerivedTraces: true)
        _ = off.start()
        off.inputOpened()
        off.finishCheckpoint(interrupted: false, foreground: true)
        #expect(try log.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func assessmentOnlyPublishesStartUntilAnExplicitStop() throws {
        defer { clean() }
        let session = matching(.unassisted)
        try listen(session, session.start())
        let bytes = try Data(contentsOf: file)
        let started = try #require(log.load().first)
        #expect(String(decoding: bytes, as: UTF8.self) ==
                "1\n\(session.id.uuidString):\(started.started):unassisted:incomplete:opened:0:0")
        try listen(session, respond(session))
        #expect(session.trial == 2 && session.completed == nil)
        #expect(try Data(contentsOf: file) == bytes)
        #expect(try log.load() == [started])
        session.finishCheckpoint(interrupted: false, foreground: true)
        session.cancel()
        let row = try #require(log.load().first)
        #expect(row.status == .abandoned && row.finished == 1 && row.stage == .responding)
        #expect(row.elapsed >= 5)
        #expect(row.line == "\(started.id.uuidString):\(started.started):unassisted:abandoned:responding:1:\(row.elapsed)")
        #expect(VocalSummary(session) == nil && session.takeConfirmedTraces() == nil)
        #expect(try VocalHistory(folder: root).verifiedRows().isEmpty)
        #expect(throws: ManualError.conflict) { try log.replace(started, with: nil) }
        #expect(try log.load() == [row])
    }

    @Test func rejectDurationsShorterThanFinishedWindows() throws {
        for finished in [1, 2] {
            let prefix = "\(UUID().uuidString):1800000000:unassisted:abandoned:responding:\(finished):"
            let seconds = 5 * finished
            #expect(throws: ManualError.invalid) { try VocalAttempt.parse(prefix + String(seconds - 1)) }
            #expect(try VocalAttempt.parse(prefix + String(seconds)).finished == finished)
        }
    }

    @Test func replayAndDelayedInterruptionDoNotScoreOrInsertTwice() throws {
        defer { clean() }
        for policy in [VocalRound.Feedback.guided, .delayed] {
            let session = matching(policy)
            try listen(session, session.start())
            if policy == .guided { try listen(session, session.replay()) }
            session.finishCheckpoint(interrupted: true, foreground: true)
            session.cancel()
            session.finishCheckpoint(interrupted: false, foreground: true)
            let entry = try #require(log.load().first)
            #expect(entry.id == session.id && entry.status == .invalid && entry.finished == 0)
            #expect(VocalSummary(session) == nil)
        }
        #expect(try log.load().count == 2)
    }

    @Test func completionRemovesOnlyItsOwnMarkerEvenWithoutSavingScore() throws {
        defer { clean() }
        let first = control()
        _ = first.start()
        first.inputOpened()
        first.finishCheckpoint(interrupted: false, foreground: true)
        let previous = try log.load()
        let session = control()
        _ = session.start()
        session.inputOpened()
        #expect(try log.load().count == 2)
        _ = try respond(session)
        #expect(session.confirmCompletion())
        session.finishCheckpoint(interrupted: false, foreground: true)
        #expect(try log.load() == previous)
        let history = VocalHistory(folder: root)
        #expect(history.summaries.isEmpty)
        let result = try #require(VocalSummary(session))
        #expect(history.save(result))
        try log.replace(previous.first, with: nil)
        #expect(try log.load().isEmpty)
        #expect(try history.verifiedRows() == [result])
    }

    @Test func backgroundLossIsAbandonedInEitherCallbackOrder() throws {
        defer { clean() }
        for audioFirst in [true, false] {
            let session = control()
            _ = session.start()
            session.inputOpened()
            session.finishCheckpoint(interrupted: audioFirst, foreground: false)
            session.cancel()
            session.finishCheckpoint(interrupted: !audioFirst, foreground: true)
            let entry = try #require(log.load().first)
            #expect(entry.id == session.id && entry.status == .abandoned && entry.stage == .responding)
            #expect(!session.checkpointFailed && session.completed == nil)
        }
        #expect(try log.load().count == 2)
    }

    @Test func staleAndRemovedMarkersCannotBeRecreatedByLateCallbacks() throws {
        defer { clean() }
        let session = control()
        _ = session.start()
        session.inputOpened()
        let old = try #require(log.load().first)
        try log.replace(old, with: nil)
        session.inputOpened()
        session.finishCheckpoint(interrupted: true, foreground: true)
        #expect(session.checkpointFailed)
        #expect(try log.load().isEmpty)
    }

    @Test func malformedAndForeignContentNeverAuthorizesRepairOrInsertion() throws {
        defer { clean() }
        let session = control()
        _ = session.start()
        session.inputOpened()
        let row = try #require(log.load().first)
        let line = row.line
        let values = ["2\n" + line, "1\n" + line + "\n" + line, "1\n" + line + ":493.88",
                      "1\n" + line.replacingOccurrences(of: ":0:0", with: ":1:0"),
                      "1\n" + line.replacingOccurrences(of: "incomplete:opened", with: "invalid:guarding"),
                      "1\n" + line.replacingOccurrences(of: "control", with: "practice"),
                      String(repeating: "1", count: 4097)]
        for contents in values {
            let data = Data(contents.utf8)
            try data.write(to: file)
            #expect(throws: (any Error).self) { try log.load() }
            #expect(throws: (any Error).self) { try log.replace(row, with: nil) }
            let other = control()
            _ = other.start()
            other.inputOpened()
            #expect(other.checkpointFailed)
            #expect(try Data(contentsOf: file) == data)
        }
        #expect(try DirectionAttempts(root: root).load().isEmpty)
    }

    @Test func capacityProtectionStageRecoveryAndLinkedFile() throws {
        defer { clean() }
        for _ in 0..<32 {
            let session = control()
            _ = session.start()
            session.inputOpened()
            session.finishCheckpoint(interrupted: false, foreground: true)
            #expect(!session.checkpointFailed)
        }
        let full = try log.load()
        #expect(full.count == 32)
        let overflow = control()
        _ = overflow.start()
        overflow.inputOpened()
        #expect(overflow.checkpointFailed)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let stage = folder.appending(path: ".pending-v1")
        try Data("1".utf8).write(to: stage)
        #expect(try log.load() == full)
        #expect(!FileManager.default.fileExists(atPath: stage.path))
        let original = folder.appending(path: "original")
        try FileManager.default.moveItem(at: file, to: original)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: original)
        #expect(throws: (any Error).self) { try log.replace(full.first, with: nil) }
        #expect(try String(contentsOf: original, encoding: .utf8) == (["1"] + full.map(\.line)).joined(separator: "\n"))
    }
}
