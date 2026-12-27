import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

/// Deliberately allows duplicate responses and injected failures. No CloudKit calls.
@MainActor
private final class MemoryCloud: HistoryCloud {
    var current: String? = "A"
    var rows: [String: [HistoryEntry]] = [:]
    var uploadAttempts = 0
    var failWrites = false
    var accountFailure: HistoryCloudError?
    var readFailure: HistoryCloudError?
    var onAccount: (() -> Void)?
    var onRead: (() -> Void)?
    var onWrite: (() -> Void)?

    func account() throws -> String {
        onAccount?()
        if let accountFailure { throw accountFailure }
        guard let current else { throw HistoryCloudError.unavailable }
        return current
    }

    func fetch(for account: String) throws -> [HistoryEntry] {
        guard current == account else { throw HistoryCloudError.changed }
        onRead?()
        if let readFailure { throw readFailure }
        return rows[account] ?? []
    }

    func upload(_ entries: [HistoryEntry], for account: String) throws {
        guard current == account else { throw HistoryCloudError.changed }
        uploadAttempts += 1
        if failWrites { throw HistoryCloudError.temporary }
        rows[account, default: []].append(contentsOf: entries)
        onWrite?()
    }
}

@MainActor
struct HistorySyncTests {
    private let completed = Date(timeIntervalSince1970: 1_800_000_000)
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let cloud = MemoryCloud()

    private func device(_ name: String) throws -> HistoryStore {
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent + name))
        return HistoryStore(root: root.appending(path: name), cloud: cloud, defaults: defaults)
    }

    private func cleanup() {
        try? FileManager.default.removeItem(at: root)
        for name in ["phone", "pad"] {
            UserDefaults.standard.removePersistentDomain(forName: root.lastPathComponent + name)
        }
    }

    private func round(_ mode: DirectionMode = .practice) throws -> DirectionRound {
        var round = try DirectionRound(mode: mode, level: 200) { 0.25 }
        for n in 1...mode.trialCount {
            let request = round.play()
            let token = try #require(request)
            round.finish(token: token, success: true, now: Double(n))
            round.answer(.higher, now: Double(n))
            round.next()
        }
        return round
    }

    @Test(arguments: [false, true])
    func laterAccountCollisionKeepsOriginalsAndHidesImportedAnswersUntilResolved(_ interrupt: Bool) async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let pad = try device("pad")
        let (practice, signal) = try PracticePlaybackTests.completed(scope: phone.answerScope)
        #expect(phone.record(practice, id: signal.id, at: completed, playback: signal))
        let score = try #require(phone.entries.first)
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent + "pad"))
        let settings = WebPreferenceReview.Store(defaults: defaults) { _ in Issue.record("Unexpected edit") }
        let vocals = VocalHistory(folder: root.appending(path: "voice"))
        let export = try FilesReview(history: phone, vocals: vocals, store: settings, details: true)
        let bytes = try #require(try export.confirm(allowingDetails: export.id))
        let restore = try FilesReview(history: pad, vocals: vocals, store: settings, restoring: bytes)
        _ = try restore.confirm(allowingDetails: restore.id)
        #expect(pad.checkedFileRow(score.id)?.answers != nil)
        let original = root.appending(path: "pad/manual").appending(path: FilesLibrary.filename)
        let preimage = try Data(contentsOf: original)
        cloud.rows["A"] = [score]
        var checks = 0
        cloud.onAccount = { [weak pad] in
            checks += 1
            // The third check occurs after caching and before consent publication.
            if checks == 3 && interrupt { pad?.suspend() }
        }
        pad.enable()
        await pad.waitForIdle()
        #expect(checks == 3)
        #expect(pad.checkedFileRow(score.id) == nil)
        if interrupt {
            #expect(!pad.enabled && pad.status == .local && pad.entries.isEmpty)
        } else {
            #expect(pad.entries == [score])
            pad.disable()
        }
        for history in [pad, try device("pad")] {
            #expect(history.filesError && history.importedFileRows.isEmpty)
            #expect(history.checkedFileRow(score.id) == nil)
            #expect(throws: ManualError.conflict) {
                try FilesReview(history: history, vocals: vocals, store: settings, details: true)
            }
        }
        #expect(try Data(contentsOf: original) == preimage)
        #expect(cloud.rows["A"] == [score] && cloud.uploadAttempts == 0)
    }

    @Test func offlineDetailsStayOnOriginDeviceAndNeverEnterCloudArchive() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let pad = try device("pad")
        let (practice, signal) = try PracticePlaybackTests.completed(scope: phone.answerScope)
        let (cloudPractice, cloudSignal) = try PracticePlaybackTests.completed(scope: phone.answerScope)
        let cloudID = cloudSignal.id
        #expect(phone.record(practice, id: signal.id, at: completed, playback: signal))
        let local = try #require(phone.entries.first)
        #expect(phone.devicePracticeTrials(local)?.count == 10)

        phone.enable()
        await phone.waitForIdle()
        #expect(cloud.uploadAttempts == 0)
        #expect(phone.record(cloudPractice, id: cloudID, at: completed, playback: cloudSignal))
        await phone.waitForIdle()
        let remote = try #require(phone.entries.first(where: { $0.id == cloudID }))
        #expect(phone.devicePracticeTrials(remote) == nil)
        #expect(!phone.canCompareDevicePractices(local, remote))
        let files = PracticeDetailFolder(url: root.appending(path: "phone/device-practice-details-v1"))
        #expect(files.load(local)?.conditions != nil)
        #expect(!FileManager.default.fileExists(atPath: files.file(cloudID).path))
        #expect(phone.devicePracticeTrials(local)?.count == 10)
        #expect(cloud.rows["A"] == [remote])

        pad.enable()
        await pad.waitForIdle()
        #expect(pad.entries == [remote])
        #expect(pad.devicePracticeTrials(remote) == nil)
        #expect(pad.devicePracticeTrials(local) == nil)
    }

    @Test func manualSyncCannotReadACompletionAwaitingAccountVerification() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        let completedRound = try round()
        #expect(phone.record(completedRound, id: UUID(), at: completed))
        // No suspension since record. The main-actor identity task is pending.
        #expect(phone.status == .checking)
        #expect(throws: ManualError.conflict) { try phone.manualRows() }
        await phone.waitForIdle()
        #expect(phone.entries.count == 1)
        #expect(try phone.manualRows().isEmpty)
        #expect(cloud.uploadAttempts == 1)
    }

    @Test func homeComparisonStopsAtAccountBoundaries() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let goal = DirectionPracticeGoal(90)
        for seconds in [0.0, 2.0] {
            let (practice, signal) = try PracticePlaybackTests.completed(scope: phone.answerScope)
            let date = completed.addingTimeInterval(seconds)
            #expect(phone.record(practice, id: signal.id, at: date, playback: signal))
        }
        let original = try #require(goal.home(in: phone).comparison)
        let previous = await original.series()?.previousCorrect
        #expect(previous == 5)
        #expect(original.mayPresent(in: phone, sceneActive: true))
        let row = try #require(HistoryEntry(
            id: UUID(), completedAt: completed.addingTimeInterval(1), mode: .practice, level: 200, correct: 9
        ))
        cloud.rows["A"] = [row]
        phone.enable()
        #expect(!original.mayPresent(in: phone, sceneActive: true))
        #expect(goal.home(in: phone).comparison == nil)
        await phone.waitForIdle()
        #expect(phone.entries.count == 3)
        #expect(goal.home(in: phone).comparison == nil)
        let relaunched = try device("phone")
        #expect(goal.home(in: relaunched).comparison == nil)
        phone.accountChanged()
        #expect(goal.home(in: phone).comparison == nil)
        phone.disable()
        // The same device pair is visible again, but an old completion cannot be reused.
        #expect(!original.mayPresent(in: phone, sceneActive: true))
        let fresh = try #require(goal.home(in: phone).comparison)
        let local = await fresh.series()?.previousCorrect
        #expect(local == 5)
        #expect(fresh.mayPresent(in: phone, sceneActive: true))
        cloud.current = "B"
        phone.enable()
        await phone.waitForIdle()
        #expect(!fresh.mayPresent(in: phone, sceneActive: true))
        let verified = try #require(goal.home(in: phone).comparison)
        #expect(verified.mayPresent(in: phone, sceneActive: true))
        phone.suspend()
        #expect(!verified.mayPresent(in: phone, sceneActive: true))
    }

    @Test func homeGoalDoesNotRetainAnotherAccountsPractice() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let goal = DirectionPracticeGoal(90)
        let row = try #require(HistoryEntry(id: UUID(), completedAt: completed, mode: .practice, level: 50, correct: 9))
        cloud.rows["A"] = [row]
        phone.enable()
        await phone.waitForIdle()
        #expect(goal.home(in: phone).latest == .practice(completed: completed, level: 50, correct: 9, met: true))
        let relaunched = try device("phone")
        #expect(relaunched.enabled && !relaunched.usingCloudArchive)
        #expect(goal.home(in: relaunched).latest == .unavailable)

        cloud.readFailure = .temporary
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.entries == [row])
        #expect(goal.home(in: phone).latest == .unavailable)
        phone.accountChanged()
        #expect(goal.home(in: phone).latest == .unavailable)
        phone.disable()
        #expect(goal.home(in: phone).latest == .empty)
        cloud.current = "B"
        cloud.readFailure = nil
        phone.enable()
        await phone.waitForIdle()
        #expect(goal.home(in: phone).latest == .empty)
        #expect(cloud.uploadAttempts == 0)
    }

    @Test func accountDiagnosticHidesPrivateHistoryAndClearsWhenDisabled() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let row = try #require(HistoryEntry(id: UUID(), completedAt: completed, mode: .practice, level: 50, correct: 4))
        cloud.rows["A"] = [row]
        phone.enable()
        await phone.waitForIdle()
        #expect(phone.entries == [row])

        cloud.accountFailure = .accountFailure(.init(stage: .accountIdentity, code: 9))
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.status == .unavailable)
        #expect(phone.entries.isEmpty)
        #expect(!phone.usingCloudArchive)
        #expect(phone.cloudDiagnostic?.supportCode == "A2-9")

        phone.disable()
        #expect(phone.status == .local)
        #expect(phone.cloudDiagnostic == nil)
        #expect(cloud.uploadAttempts == 0)
    }

    @Test func failedFirstEnableDoesNotPersistConsentOrExportNewRounds() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let (completedRound, signal) = try PracticePlaybackTests.completed(scope: phone.answerScope)
        let id = signal.id
        cloud.onRead = { #expect(phone.record(completedRound, id: id, at: completed, playback: signal)) }
        cloud.readFailure = .operationFailure(.init(stage: .zoneCreate, code: 4))
        phone.enable()
        await phone.waitForIdle()
        #expect(!phone.enabled)
        #expect(!phone.usingCloudArchive)
        #expect(phone.cloudDiagnostic?.supportCode == "Z2-4")
        #expect(phone.entries.map(\.id) == [id])
        #expect(phone.entries.allSatisfy { phone.devicePracticeTrials($0) == nil })
        let files = PracticeDetailFolder(url: root.appending(path: "phone/device-practice-details-v1"))
        #expect(!FileManager.default.fileExists(atPath: files.file(id).path))
        let reopened = try device("phone")
        #expect(!reopened.enabled)
        cloud.onRead = nil
        cloud.readFailure = nil
        reopened.refresh()
        await reopened.waitForIdle()
        #expect(!reopened.enabled)
        reopened.enable()
        await reopened.waitForIdle()
        #expect(reopened.enabled)
        #expect(reopened.entries.map(\.id) == [id])
        #expect(cloud.uploadAttempts == 0)
    }

    @Test func anchorVersionIsRequiredInProductionAndLegacyIsDevelopmentOnly() {
        #expect(HistoryCloudAnchorSchema.accepts(keys: ["schemaVersion"], version: 1, allowsLegacy: false))
        #expect(HistoryCloudAnchorSchema.accepts(keys: ["schemaVersion"], version: 1, allowsLegacy: true))
        #expect(HistoryCloudAnchorSchema.accepts(keys: [], version: nil, allowsLegacy: true))
        #expect(!HistoryCloudAnchorSchema.accepts(keys: [], version: nil, allowsLegacy: false))
        #expect(!HistoryCloudAnchorSchema.accepts(keys: ["schemaVersion"], version: nil, allowsLegacy: true))
        #expect(!HistoryCloudAnchorSchema.accepts(keys: ["schemaVersion"], version: 2, allowsLegacy: false))
        #expect(!HistoryCloudAnchorSchema.accepts(keys: ["schemaVersion", "unexpected"], version: 1, allowsLegacy: true))
    }

    @Test func productionRequiresFreshConsentWithoutLosingLocalHistory() async throws {
        defer { cleanup() }
        let defaults = try #require(UserDefaults(suiteName: root.lastPathComponent + "phone"))
        let deviceRoot = root.appending(path: "phone")
        let deviceID = UUID()
        let development = try device("phone")
        let completedRound = try round()
        #expect(development.record(completedRound, id: deviceID, at: completed))
        development.enable()
        await development.waitForIdle()
        #expect(development.enabled)
        #expect(cloud.uploadAttempts == 0)

        let productionCloud = MemoryCloud()
        productionCloud.current = "production-A"
        let production = HistoryStore(
            root: deviceRoot, cloud: productionCloud, defaults: defaults, cloudEnvironment: .production
        )
        #expect(production.supported)
        #expect(!production.enabled)
        production.refresh()
        await production.waitForIdle()
        #expect(production.entries.map(\.id) == [deviceID])
        #expect(productionCloud.uploadAttempts == 0)
        production.enable()
        await production.waitForIdle()
        #expect(production.enabled)
        #expect(productionCloud.uploadAttempts == 0)
        production.disable()
        let restarted = HistoryStore(
            root: deviceRoot, cloud: productionCloud, defaults: defaults, cloudEnvironment: .production
        )
        #expect(!restarted.enabled)
        #expect(try device("phone").enabled)
    }

    @Test func operationDiagnosticClearsAfterSuccessfulRetry() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        cloud.readFailure = .operationFailure(.init(stage: .zoneCreate, code: 4))
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.enabled)
        #expect(try device("phone").enabled)
        #expect(phone.status == .pending)
        #expect(phone.cloudDiagnostic?.supportCode == "Z2-4")
        #expect(cloud.uploadAttempts == 0)

        cloud.readFailure = nil
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.status == .reconciled)
        #expect(phone.cloudDiagnostic == nil)
    }

    @Test func defaultIsLocalAndRelaunchIsIdempotent() async throws {
        defer { cleanup() }
        let first = try device("phone")
        let session = try round()
        let id = UUID()
        #expect(first.record(session, id: id, at: completed))
        #expect(first.record(session, id: id, at: completed.addingTimeInterval(1)))
        let reopened = try device("phone")
        #expect(reopened.entries == first.entries)
        #expect(reopened.entries.count == 1)
        #expect(!reopened.enabled)
        reopened.enable()
        await reopened.waitForIdle()
        #expect(cloud.uploadAttempts == 0)
        #expect(reopened.entries.count == 1)
    }

    @Test func separateDevicesConvergeAfterFailureAndRestart() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let pad = try device("pad")
        phone.enable()
        pad.enable()
        await phone.waitForIdle()
        await pad.waitForIdle()
        let session = try round()
        cloud.failWrites = true
        #expect(phone.record(session, id: UUID(), at: completed))
        await phone.waitForIdle()
        #expect(phone.status == .pending)
        #expect(phone.entries.count == 1)
        cloud.failWrites = false
        // Equal time and score are not evidence of identity.
        #expect(pad.record(session, id: UUID(), at: completed))
        await pad.waitForIdle()
        let restarted = try device("phone")
        restarted.refresh()
        await restarted.waitForIdle()
        pad.refresh()
        await pad.waitForIdle()
        #expect(restarted.entries == pad.entries)
        #expect(pad.entries.count == 2)
        #expect(pad.status == .reconciled)
        let attempts = cloud.uploadAttempts
        cloud.rows["A"] = pad.entries + pad.entries
        pad.refresh()
        await pad.waitForIdle()
        #expect(pad.entries.count == 2)
        #expect(cloud.uploadAttempts == attempts)
    }

    @Test func unavailableOrChangedAccountCannotAccessOtherHistory() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        cloud.current = nil
        phone.enable()
        await phone.waitForIdle()
        #expect(phone.status == .unavailable)
        #expect(!phone.enabled)
        cloud.current = "A"
        phone.enable()
        await phone.waitForIdle()
        let assessment = try round(.assessment)
        #expect(phone.record(assessment, id: UUID(), at: completed))
        await phone.waitForIdle()
        phone.accountChanged()
        #expect(phone.entries.isEmpty)
        cloud.current = "B"
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.status == .changed)
        #expect(phone.entries.isEmpty)
        phone.disable()
        phone.enable()
        await phone.waitForIdle()
        #expect(phone.entries.isEmpty)
        #expect(cloud.rows["B"] == nil)
        phone.disable()
        cloud.current = "A"
        phone.enable()
        await phone.waitForIdle()
        #expect(phone.entries.first?.mode == .assessment)
        #expect(cloud.uploadAttempts == 1)
    }

    @Test func rejectCollisionWithoutOverwritingLocalScore() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        let session = try round()
        let id = UUID()
        #expect(phone.record(session, id: id, at: completed))
        await phone.waitForIdle()
        let altered = try #require(HistoryEntry(id: id, completedAt: completed, mode: .practice, level: 200, correct: 0))
        cloud.rows["A"] = [altered]
        phone.refresh()
        await phone.waitForIdle()
        #expect(phone.status == .invalid)
        #expect(phone.entries.first?.correct == 5)
        #expect(cloud.rows["A"] == [altered])
    }

    @Test func signOutDuringReadDiscardsLateResponse() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        let row = try #require(HistoryEntry(id: UUID(), completedAt: completed, mode: .practice, level: 50, correct: 4))
        cloud.rows["A"] = [row]
        cloud.onRead = {
            cloud.current = "B"
            phone.accountChanged()
        }
        phone.enable()
        await phone.waitForIdle()
        cloud.onRead = nil
        #expect(phone.status == .changed)
        #expect(phone.entries.isEmpty)
        #expect(cloud.uploadAttempts == 0)
    }

    @Test func completionDuringUploadIsRetriedWithoutDuplication() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        let session = try round()
        cloud.onWrite = {
            cloud.onWrite = nil
            _ = phone.record(session, id: UUID(), at: completed)
        }
        _ = phone.record(session, id: UUID(), at: completed)
        await phone.waitForIdle()
        #expect(cloud.rows["A"]?.count == 2)
        #expect(phone.entries.count == 2)
        #expect(phone.status == .reconciled)
    }

    @Test func unverifiedCompletionNeverJoinsAFutureRefresh() async throws {
        defer { cleanup() }
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        cloud.current = nil
        let session = try round()
        let id = UUID()
        #expect(phone.record(session, id: id, at: completed))
        await phone.waitForIdle()
        #expect(phone.status == .unavailable)
        let restarted = try device("phone")
        cloud.current = "A"
        restarted.refresh()
        await restarted.waitForIdle()
        #expect(restarted.entries.first?.id == id)
        #expect(cloud.uploadAttempts == 0)
        let second = UUID()
        #expect(restarted.record(session, id: second, at: completed))
        restarted.suspend()
        restarted.refresh()
        await restarted.waitForIdle()
        #expect(restarted.entries.count == 2)
        #expect(cloud.uploadAttempts == 0)
    }

    @Test func removedServerRowsAreNeverRecreatedFromCache() async throws {
        defer { cleanup() }
        let row = try #require(HistoryEntry(id: UUID(), completedAt: completed, mode: .practice, level: 100, correct: 8))
        cloud.rows["A"] = [row]
        let phone = try device("phone")
        phone.enable()
        await phone.waitForIdle()
        let session = try round()
        #expect(phone.record(session, id: UUID(), at: completed))
        await phone.waitForIdle()
        #expect(cloud.rows["A"]?.count == 2)
        cloud.rows["A"] = []
        let restarted = try device("phone")
        restarted.refresh()
        await restarted.waitForIdle()
        #expect(restarted.entries.count == 2)
        #expect(cloud.rows["A"]?.isEmpty == true)
        #expect(cloud.uploadAttempts == 1)
    }
}
