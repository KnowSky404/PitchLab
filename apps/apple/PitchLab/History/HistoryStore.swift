import Foundation
import Observation
import PitchLabCore

struct HistoryCloudDiagnostic: Equatable {
    enum Stage: String {
        case accountStatus = "A1"
        case accountIdentity = "A2"
        case zoneRead = "Z1"
        case zoneCreate = "Z2"
        case historyRead = "H1"
        case anchorRead = "H2"
        case recordSave = "W1"
    }

    let stage: Stage
    let code: Int?

    /// Fixed stage and optional numeric code only. Never show or store the errors' payloads.
    var supportCode: String {
        code.map { "\(stage.rawValue)-\($0)" } ?? stage.rawValue
    }
}

enum HistoryCloudError: Error, Equatable {
    case unavailable, changed, invalid, temporary
    case accountFailure(HistoryCloudDiagnostic)
    case operationFailure(HistoryCloudDiagnostic)
}

enum HistoryCloudAnchorSchema {
    static let versionKey = "schemaVersion"
    static let version: Int64 = 1

    static func accepts(keys: [String], version stored: Int64?, allowsLegacy: Bool) -> Bool {
        if keys.isEmpty { return allowsLegacy && stored == nil }
        return keys == [versionKey] && stored == version
    }
}

@MainActor
protocol HistoryCloud: AnyObject {
    func account() async throws -> String
    func fetch(for account: String) async throws -> [HistoryEntry]
    func upload(_ entries: [HistoryEntry], for account: String) async throws
}

/// Device-only history never becomes an upload queue. Each opted-in account has
/// a distinct local archive. A verified account is required to open that archive.
@MainActor
@Observable
final class HistoryStore {
    enum Status: Equatable {
        case local, checking, reconciled, unavailable, changed, pending, invalid
    }

    private let root: URL
    private let cloud: (any HistoryCloud)?
    private let defaults: UserDefaults
    enum CloudEnvironment {
        case development, production

        var consentKey: String {
            switch self {
            case .development: "pitchLab.history.v1.consent"
            case .production: "pitchLab.history.v1.production.consent"
            }
        }
    }

    private let consentKey: String
    private var binding: String?
    private var verified: String?
    private var sourceRevision = UUID()
    private var local: [HistoryEntry] = [] { didSet { sourceRevision = UUID() } }
    private var exchange: [ExchangeRow] = [] { didSet { sourceRevision = UUID() } }
    private var vocalStamp: ClearFile?
    private var vocalIDs: Set<UUID> = []
    private(set) var vocalArchiveFailed = false
    private(set) var vocalRevision = UUID()
    private var importedFiles = FilesLibrary(rows: []) { didSet { sourceRevision = UUID() } }
    private(set) var filesError = false
    private(set) var filesRecoveryRequired = false

    func requireFilesRecovery() { filesRecoveryRequired = true }
    private var restoredDirections: [ExchangeRow] = []
    private var restoredMixed: [WebSession] = []
    private(set) var restoreRevision = UUID()
    final class WebExportLease { fileprivate init() {} }
    @ObservationIgnored private weak var webExportLease: WebExportLease?
    private(set) var restoreError = false
    private(set) var exchangeError = false
    #if DEBUG && targetEnvironment(simulator)
    @ObservationIgnored var afterFilePublication: (() throws -> Void)?
    #endif
    var sharedHistory: [ExchangeRow] {
        guard !exchangeError else { return [] }
        let deviceIDs = Set(local.map { $0.id.uuidString })
        return exchange.filter { !deviceIDs.contains($0.id) }.sorted { $0.completedAt > $1.completedAt }
    }
    private var scoped: [HistoryEntry] = []
    private(set) var status: Status = .local
    private(set) var storageError = false
    private(set) var cloudDiagnostic: HistoryCloudDiagnostic?
    @ObservationIgnored private var checks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var generation = UUID()
    @ObservationIgnored private var repeatRequested = false

    func attempts(for mode: DirectionMode) -> DirectionAttempts {
        DirectionAttempts(root: root, mode: mode)
    }

    var allowsAttempt: Bool { !enabled && operation == nil && status == .local && !storageError }

    /// Recover after a stop between a successful score write and checkpoint
    /// retirement. Never use an imported or account-scoped score as evidence.
    func unfinished(_ mode: DirectionMode) throws -> AttemptList {
        let attempts = attempts(for: mode)
        var result = AttemptList()
        for row in try attempts.load() {
            if storageError {
                result.conflicts.insert(row.id)
            } else if let score = local.first(where: { $0.id == row.id }) {
                if row.status == .incomplete, score.mode == row.mode, score.level == row.level,
                   row.answered == score.total - 1, row.valid == score.total,
                   (try? device.load(row.id)) == score {
                    try attempts.replace(row, with: nil)
                    continue
                }
                // Suppress automatic reconciliation for this ID only. Keep
                // explicit checkpoint deletion available without touching scores.
                result.conflicts.insert(row.id)
            }
            result.rows.append(row)
        }
        return result
    }

    var practicePause: PracticePauseFile { PracticePauseFile(root: root) }
    // Filtered lists may also contain account, exchange, vocal and unfinished rows.
    // The report continues to cover only completed Direction scores on this device.
    func hasReportScores(_ selection: HistorySelection, in calendar: Calendar) -> Bool {
        !storageError && local.contains {
            selection.matches(mode: $0.mode, level: $0.level, date: $0.completedAt, in: calendar)
        }
    }

    var hasDeviceHistory: Bool { !local.isEmpty }
    var supported: Bool { cloud != nil }
    var enabled: Bool { binding != nil }
    var usingCloudArchive: Bool { verified != nil }
    var entries: [HistoryEntry] { (local + scoped).sorted(by: Self.newestFirst) }

    private nonisolated static func newestFirst(_ lhs: HistoryEntry, _ rhs: HistoryEntry) -> Bool {
        lhs.completedAt == rhs.completedAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.completedAt > rhs.completedAt
    }

    static func live() -> HistoryStore {
        let root = URL.applicationSupportDirectory.appending(path: "PitchLabHistory")
        #if DEBUG
        // A new, isolated archive per UI test, reused by relaunches of that test.
        if let value = ProcessInfo.processInfo.environment["PITCHLAB_TEST_HISTORY"],
           let id = UUID(uuidString: value) {
            return HistoryStore(root: URL.temporaryDirectory.appending(path: id.uuidString))
        }
        #endif
        #if !targetEnvironment(simulator) && ((DEBUG && PITCHLAB_CLOUDKIT) || (!DEBUG && PITCHLAB_CLOUDKIT_TESTFLIGHT))
        #if PITCHLAB_CLOUDKIT_TESTFLIGHT && !DEBUG
        return HistoryStore(root: root, cloud: CloudKitHistory(), cloudEnvironment: .production)
        #else
        return HistoryStore(root: root, cloud: CloudKitHistory())
        #endif
        #else
        return HistoryStore(root: root)
        #endif
    }

    init(
        root: URL,
        cloud: (any HistoryCloud)? = nil,
        defaults: UserDefaults = .standard,
        cloudEnvironment: CloudEnvironment = .development
    ) {
        self.root = root
        self.cloud = cloud
        self.defaults = defaults
        consentKey = cloudEnvironment.consentKey
        if cloud != nil { binding = defaults.string(forKey: consentKey) }
        do {
            local = try device.load()
            let imported = try manual.load()
            try validate(imported, against: local, allowMatching: false)
            local += imported
        } catch {
            storageError = true
        }
        do {
            let rows = try manual.loadExchange()
            try manual.rejectAccountKeys(rows.map(\.id))
            try checkOverlap(rows)
            exchange = rows
        } catch {
            exchangeError = true
        }
        do {
            let original = try manual.loadRestoredWeb()
            let mixed = try manual.loadWebSessions()
            guard Set(original.map(\.id)).isDisjoint(with: mixed.map(\.id)) else { throw ManualError.conflict }
            restoredDirections = original
            restoredMixed = mixed
        } catch {
            restoreError = true
        }
        do {
            let saved = try manual.portableLibrary()
            let keys = Set(saved.rows.map { $0.id.uuidString })
            guard keys.isDisjoint(with: local.map { $0.id.uuidString }),
                  keys.isDisjoint(with: exchange.map(\.id)),
                  keys.isDisjoint(with: restoredSessions.map(\.id)) else { throw ManualError.conflict }
            if !keys.isEmpty { try manual.rejectAccountKeys(Array(keys)) }
            importedFiles = saved
        } catch {
            filesError = true
        }
        do { indexVocal(try VocalArchive(root: root)) }
        catch { vocalArchiveFailed = true }
    }

    private var device: HistoryFolder { HistoryFolder(url: root.appending(path: "device")) }

    private var practiceDetailsRevision = UUID()
    private var answerEpoch = UUID()

    // A transient capability, never derived from checkpoint or sync consent.
    var answerScope: UUID? { allowsAttempt ? answerEpoch : nil }

    private func answers(for mode: DirectionMode) -> PracticeDetailFolder {
        mode == .practice ? practiceDetails :
            PracticeDetailFolder(url: root.appending(path: "device-assessment-answers-v2"))
    }

    func deviceAnswers(_ entry: HistoryEntry) -> [PracticeDetailFolder.Trial]? {
        deviceDetail(entry)?.trials
    }

    #if DEBUG && targetEnvironment(simulator)
    func clearDevicePracticeDetails() -> PracticeDetailFolder.ClearResult {
        let result = practiceDetails.clear()
        practiceDetailsRevision = UUID()
        return result
    }
    #endif

    private var practiceDetails: PracticeDetailFolder {
        PracticeDetailFolder(url: root.appending(path: "device-practice-details-v1"))
    }

    // Snapshot the same visible practices once for both lines on Home. A cold start
    // can still say local while an existing cloud binding awaits verification.
    func homePractices() -> (recent: [HistoryEntry], comparison: PracticeComparison?)? {
        guard !storageError, status == .local || status == .reconciled,
              !enabled || (usingCloudArchive && status == .reconciled) else { return nil }
        // One pass over resident summaries. Keep only the comparison window and
        // one extra row to detect a tied timestamp. No archive I/O or full sort.
        let capacity = PracticeDetailFolder.limit + 1
        var recent: [HistoryEntry] = []
        var accountIDs: Set<UUID> = []
        for (source, fromAccount) in [(local, false), (scoped, true)] {
            for row in source where row.mode == .practice {
                if recent.count == capacity, let last = recent.last {
                    guard Self.newestFirst(row, last) else { continue }
                    accountIDs.remove(recent.removeLast().id)
                }
                let position = recent.firstIndex { Self.newestFirst(row, $0) } ?? recent.count
                recent.insert(row, at: position)
                if fromAccount { accountIDs.insert(row.id) }
            }
        }
        guard recent.count >= 2 else { return (recent, nil) }
        let comparison = PracticeComparison(
            recent: recent, scopedIDs: accountIDs, device: device.url,
            details: practiceDetails.url, revision: practiceDetailsRevision,
            accessGeneration: generation, usingCloudArchive: usingCloudArchive
        )
        return (recent, comparison)
    }

    func devicePracticeTrials(_ entry: HistoryEntry) -> [PracticeDetailFolder.Trial]? {
        entry.mode == .practice ? deviceAnswers(entry) : nil
    }

    func canCompareDevicePractices(_ first: HistoryEntry, _ second: HistoryEntry) -> Bool {
        guard first.id != second.id, first.level == second.level,
              let lhs = deviceDetail(first)?.conditions,
              let rhs = deviceDetail(second)?.conditions else { return false }
        return lhs == rhs
    }

    private func deviceDetail(_ entry: HistoryEntry) -> PracticeDetailFolder.Detail? {
        // Re-render an open history detail after a deletion attempt, even
        // when only some sidecars were removed before an I/O error.
        _ = practiceDetailsRevision
        // Imported and account-scoped rows are never eligible, even if their
        // UUID/score resembles a current device row.
        guard !storageError, local.contains(entry),
              let score = PracticeDetailFolder.readComplete(device.file(entry.id), maximum: 1024),
              (try? JSONDecoder().decode(HistoryEntry.self, from: score)) == entry else { return nil }
        return answers(for: entry.mode).load(entry)
    }

    func activityScope(vocals: VocalHistory, sceneActive: Bool) -> UUID? {
        guard sceneActive, !storageError, !exchangeError, !vocals.failed,
              status == .local || status == .reconciled,
              !enabled || (usingCloudArchive && status == .reconciled),
              operation == nil, checks.isEmpty else { return nil }
        return generation
    }

    /// Local includes confirmed Apple backup imports. Never read shared exchange,
    /// private account rows or a completion awaiting its identity decision.
    func recentActivity(vocals: VocalHistory, sceneActive: Bool) -> RecentActivity? {
        guard activityScope(vocals: vocals, sceneActive: sceneActive) != nil else { return nil }
        return RecentActivity(direction: local, vocals: vocals.visibleSummaries)
    }

    private var manual: ManualArchive { ManualArchive(root: root) }

    /// A training completion awaiting an identity check still has a device file.
    /// Wait for that decision before previewing or confirming a manual transfer.
    func manualRows() throws -> [HistoryEntry] {
        guard !storageError, checks.isEmpty else { throw ManualError.conflict }
        let rows = try device.load() + manual.load()
        let ordered = rows.sorted { $0.id.uuidString < $1.id.uuidString }
        guard ordered == local.sorted(by: { $0.id.uuidString < $1.id.uuidString }) else {
            throw ManualError.conflict
        }
        try manual.rejectAccountIDs(in: rows)
        return ordered
    }

    private func checkOverlap(_ rows: [ExchangeRow]) throws {
        guard Set(rows.map(\.id)).count == rows.count else { throw ManualError.invalid }
        let indexed = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        for item in local {
            if let existing = indexed[item.id.uuidString], existing != (try ExchangeRow(apple: item)) {
                throw ManualError.conflict
            }
        }
    }

    func transferRows(_ scope: ManualProvider.Scope) throws -> [ExchangeRow] {
        let deviceRows = try manualRows().map(ExchangeRow.init(apple:))
        if scope == .apple { return deviceRows }
        guard !exchangeError, try manual.loadExchange() == exchange else { throw ManualError.conflict }
        try manual.rejectAccountKeys(exchange.map(\.id))
        return try DirectionExchange.merge(deviceRows, exchange)
    }

    func validateTransfer(_ rows: [ExchangeRow], incoming: Bool = true) throws {
        try manual.rejectAccountKeys(rows.map(\.id))
        try checkOverlap(rows)
        // Check both import orders without ever adding a restored row to a transfer.
        if incoming && !rows.isEmpty {
            guard !restoreError else { throw ManualError.conflict }
            try rejectFileOverlap(rows.map(\.id))
            try verifyRestoredWeb()
            let imported = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            for session in restoredSessions {
                if let row = imported[session.id], WebSession.direction(row) != session {
                    throw ManualError.conflict
                }
            }
        }
        let existing = Dictionary(uniqueKeysWithValues: exchange.map { ($0.id, $0) })
        for row in rows {
            if let prior = existing[row.id], prior != row { throw ManualError.conflict }
        }
    }

    func importExchange(_ rows: [ExchangeRow], expected: [ExchangeRow], fromFile: Bool = false) throws {
        guard try transferRows(.exchange) == expected else { throw ManualError.conflict }
        try validateTransfer(rows)
        let union = try DirectionExchange.merge(expected, rows)
        let additions = union.dropFirst(expected.count)
        guard !additions.isEmpty else { return }
        let next = (exchange + additions).sorted { $0.id < $1.id }
        if fromFile {
            do {
                try manual.commitFileImport(next, replacing: exchange) {
                    #if DEBUG && targetEnvironment(simulator)
                    try afterFilePublication?()
                    #endif
                    try rejectFileOverlap(next.map(\.id))
                }
            } catch ManualError.uncertain {
                exchangeError = true
                throw ManualError.uncertain
            }
        } else {
            try manual.replaceExchange(next)
        }
        exchange = next
    }

    func validateManualIncoming(_ rows: [HistoryEntry]) throws {
        try validateTransfer(rows.map(ExchangeRow.init(apple:)))
    }

    func importManual(_ rows: [HistoryEntry], expected: [HistoryEntry]) throws {
        guard try manualRows() == expected else { throw ManualError.conflict }
        try validateManualIncoming(rows)
        let merged = try ManualBackup.merge(expected, rows)
        let additions = Array(merged.dropFirst(expected.count))
        guard !additions.isEmpty else { return }
        try manual.replace(try manual.load() + additions)
        local += additions
    }

    private func cache(_ key: String) -> HistoryFolder {
        HistoryFolder(url: root.appending(path: "cache-" + key))
    }

    private func queue(_ key: String) -> HistoryFolder {
        HistoryFolder(url: root.appending(path: "pending-" + key))
    }

    /// Called directly on the final answer, independent of view or network lifetime.
    @discardableResult
    func record(
        _ round: DirectionRound, id: UUID, at date: Date = .now, playback: PracticePlayback? = nil
    ) -> Bool {
        guard let entry = HistoryEntry(id: id, completedAt: date, round: round) else { return false }
        if let prior = (local + scoped).first(where: { $0.id == id }) {
            return prior.mode == entry.mode && prior.level == entry.level && prior.correct == entry.correct
        }
        do {
            guard !vocalIDs.contains(id), !exchange.contains(where: { $0.id == id.uuidString }),
                  !importedFiles.rows.contains(where: { $0.id == id }) else { return false }
            try device.save(entry)
            local.append(entry)
            if let playback, let scope = answerScope {
                // A missing permission, full folder or failed write cannot undo a valid score.
                try? answers(for: entry.mode).save(round, for: entry, device: device, playback: playback, scope: scope)
            }
            if let verified, let cloud, status != .invalid {
                checkEligibility(entry, key: verified, cloud: cloud)
            }
            return true
        } catch {
            storageError = true
            return false
        }
    }

    /// Eligibility is one-shot. Failed checks, backgrounding and relaunch
    /// leave an ordinary device-only file that refresh() will never inspect.
    private func checkEligibility(_ entry: HistoryEntry, key: String, cloud: any HistoryCloud) {
        let ticket = generation
        status = .checking
        cloudDiagnostic = nil
        checks[entry.id] = Task {
            defer { checks[entry.id] = nil }
            do {
                let current = try await cloud.account()
                guard ticket == generation, !Task.isCancelled else { return }
                guard current == key, verified == key else { throw HistoryCloudError.changed }
                try device.move(entry.id, to: queue(key))
                local.removeAll { $0.id == entry.id }
                scoped.append(entry)
                refresh()
            } catch {
                guard ticket == generation else { return }
                failed(error)
            }
        }
    }

    func enable() {
        guard !enabled, supported, operation == nil else { return }
        answerEpoch = UUID()
        begin(enrolling: true)
    }

    func disable() {
        invalidate()
        defaults.removeObject(forKey: consentKey)
        binding = nil
        returnToLocalHistory()
    }

    private func returnToLocalHistory() {
        // Account cache entries may have arrived while local files were
        // hidden. Apply the same conflict policy here and on cold launch.
        if !importedFiles.rows.isEmpty {
            do { try manual.rejectAccountKeys(importedFiles.rows.map { $0.id.uuidString }) }
            catch { filesError = true }
        }
        status = .local
    }

    func suspend() {
        answerEpoch = UUID()
        guard enabled || operation != nil else { return }
        invalidate()
        if enabled { status = .pending }
        else { returnToLocalHistory() }
    }

    func accountChanged() {
        answerEpoch = UUID()
        guard enabled || operation != nil else { return }
        invalidate()
        status = .changed
    }

    private func invalidate() {
        answerEpoch = UUID()
        generation = UUID()
        checks.values.forEach { $0.cancel() }
        checks.removeAll()
        operation?.cancel()
        operation = nil
        repeatRequested = false
        cloudDiagnostic = nil
        verified = nil
        scoped = []
    }

    func refresh() {
        guard enabled else { return }
        if operation != nil {
            repeatRequested = true
        } else {
            begin(enrolling: false)
        }
    }

    private func begin(enrolling: Bool) {
        guard let cloud else { return }
        let ticket = generation
        status = .checking
        cloudDiagnostic = nil
        operation = Task {
            defer {
                if ticket == generation {
                    operation = nil
                    if repeatRequested {
                        repeatRequested = false
                        refresh()
                    }
                }
            }
            do {
                let key = try await cloud.account()
                try Task.checkCancellation()
                guard ticket == generation else { return }
                guard enrolling || binding == key else { throw HistoryCloudError.changed }
                let confirmed = try cache(key).load()
                let waiting = try queue(key).load()
                try validate(waiting, against: confirmed, allowMatching: false)
                let saved = confirmed + waiting
                try rejectSharedIDs(saved)
                try validate(saved, against: local, allowMatching: false)
                if !enrolling {
                    verified = key
                    scoped = saved
                }
                let remote = try await cloud.fetch(for: key)
                try Task.checkCancellation()
                guard try await cloud.account() == key else { throw HistoryCloudError.changed }
                try Task.checkCancellation()
                try rejectSharedIDs(remote)
                try validate(remote, against: local, allowMatching: false)
                let visible = enrolling ? saved : scoped
                try validate(remote, against: visible, allowMatching: true)
                let existing = Set(visible.map(\.id))
                let remoteIDs = Set(remote.map(\.id))
                for entry in remote where !existing.contains(entry.id) {
                    try cache(key).save(entry)
                }
                let pending = try queue(key).load()
                let reconciled = try cache(key).load() + pending
                if !enrolling { scoped = reconciled }
                let missing = pending.filter { !remoteIDs.contains($0.id) }
                if !missing.isEmpty { try await cloud.upload(missing, for: key) }
                try Task.checkCancellation()
                guard try await cloud.account() == key else { throw HistoryCloudError.changed }
                guard ticket == generation else { return }
                if enrolling {
                    // A local or manual record can arrive while the last account
                    // check is suspended; revalidate before exposing the archive.
                    try rejectSharedIDs(reconciled)
                    try validate(reconciled, against: local, allowMatching: false)
                }
                for entry in pending { try queue(key).move(entry.id, to: cache(key)) }
                if enrolling {
                    // Do not persist consent or expose the private archive until the
                    // first explicit check finishes on the verified account.
                    binding = key
                    defaults.set(key, forKey: consentKey)
                    verified = key
                    scoped = reconciled
                }
                status = .reconciled
            } catch {
                guard ticket == generation else { return }
                failed(error)
            }
        }
    }

    private func rejectSharedIDs(_ rows: [HistoryEntry]) throws {
        let shared = Set(exchange.map(\.id))
        guard rows.allSatisfy({ !shared.contains($0.id.uuidString) }) else { throw HistoryCloudError.invalid }
    }

    private func validate(_ incoming: [HistoryEntry], against saved: [HistoryEntry], allowMatching: Bool) throws {
        var seen: [UUID: HistoryEntry] = [:]
        for row in saved { seen[row.id] = row }
        let other = Set(seen.keys)
        for row in incoming {
            if let prior = seen[row.id], prior != row || (!allowMatching && other.contains(row.id)) {
                throw HistoryCloudError.invalid
            }
            seen[row.id] = row
        }
    }

    private func failed(_ error: Error) {
        switch error {
        case HistoryCloudError.accountFailure(let diagnostic):
            invalidate()
            status = .unavailable
            cloudDiagnostic = diagnostic
        case HistoryCloudError.operationFailure(let diagnostic):
            status = .pending
            cloudDiagnostic = diagnostic
        case HistoryCloudError.changed, HistoryCloudError.unavailable:
            invalidate()
            status = (error as? HistoryCloudError) == .changed ? .changed : .unavailable
        case HistoryCloudError.invalid, is HistoryFolder.Failure, is DecodingError:
            status = .invalid
        default:
            status = .pending
        }
    }

    func waitForIdle() async {
        while let task = operation ?? checks.values.first { await task.value }
    }
}

// This device-only store is not an input to transferRows, native summaries or cloud queues.
extension HistoryStore {
    var webRestoreToken: UUID? {
        guard !enabled, status == .local, operation == nil, checks.isEmpty,
              !storageError, !exchangeError, !restoreError else { return nil }
        return generation
    }

    private func invalidateRestoredWeb() {
        restoreError = true
        restoredDirections = []
        restoredMixed = []
    }

    private func verifyRestoredWeb() throws {
        do {
            guard try manual.loadRestoredWeb() == restoredDirections, try manual.loadWebSessions() == restoredMixed
            else { throw ManualError.conflict }
        } catch {
            invalidateRestoredWeb()
            throw error
        }
    }

    var restoredWeb: [ExchangeRow] {
        restoredDirections + restoredMixed.compactMap {
            if case .direction(let row) = $0 { return row }
            return nil
        }
    }

    var restoredSessions: [WebSession] { sessions(in: .direction) + restoredMixed }

    func sessions(in archive: WebRestoreArchive) -> [WebSession] {
        switch archive {
        case .direction: restoredDirections.map(WebSession.direction)
        case .sessions: restoredMixed
        }
    }

    func checkRestore(_ rows: [WebSession], token: UUID, vocals: VocalHistory) throws -> [ExchangeRow] {
        guard token == webRestoreToken else { throw ManualError.conflict }
        try verifyRestoredWeb()
        try rejectFileOverlap(rows.map(\.id))
        try manual.rejectAccountKeys(rows.map(\.id))
        let native = try vocals.verifiedRows().map { $0.id.uuidString }
        guard Set(native).isDisjoint(with: rows.map(\.id)) else { throw ManualError.conflict }
        let outside = try transferRows(.exchange)
        let index = Dictionary(uniqueKeysWithValues: outside.map { ($0.id, $0) })
        for row in rows {
            if let existing = index[row.id], WebSession.direction(existing) != row { throw ManualError.conflict }
        }
        return outside
    }

    func replaceRestoredWeb(
        _ next: [WebSession], replacing prior: [WebSession], in archive: WebRestoreArchive,
        token: UUID, revision: UUID, validatePublication: () throws -> Void = {}
    ) throws {
        try Task.checkCancellation()
        guard token == webRestoreToken, revision == restoreRevision, prior == sessions(in: archive) else {
            throw ManualError.conflict
        }
        try verifyRestoredWeb()
        func published() throws {
            #if DEBUG && targetEnvironment(simulator)
            try afterFilePublication?()
            #endif
            try validatePublication()
            // Every Web restore entry point must check the portable library
            // inside this swap. Keep removal possible on a damaged device.
            if next.count > prior.count { try rejectFileOverlap(next.map(\.id)) }
            // The atomic swap only verifies its own target. A concurrent change
            // to the other store must abort publication before updating the UI.
            switch archive {
            case .direction:
                guard try manual.loadWebSessions() == restoredMixed else { throw ManualError.conflict }
            case .sessions:
                guard try manual.loadRestoredWeb() == restoredDirections else { throw ManualError.conflict }
            }
        }
        do {
            switch archive {
            case .direction:
                let rows = try archive.directions(next)
                try manual.commitFileImport(rows, replacing: restoredDirections, archive: .restored,
                                            afterPublication: published)
                restoredDirections = rows
            case .sessions:
                try manual.commitSessions(next, replacing: prior, afterPublication: published)
                restoredMixed = next
            }
        } catch ManualError.uncertain {
            invalidateRestoredWeb()
            throw ManualError.uncertain
        } catch {
            try verifyRestoredWeb()
            throw error
        }
        restoreRevision = UUID()
    }
}

extension HistoryStore {
    /// One explicit Files review. Never promote a shared or account record to local history.
    struct AppleFileReview: Identifiable {
        let id = UUID()
        fileprivate let token: UUID
        fileprivate let local: [HistoryEntry]
        fileprivate let original: Data?
        fileprivate let incoming: [HistoryEntry]?
        fileprivate let newRows: [HistoryEntry]
        var restoring: Bool { incoming != nil }
        var count: Int { incoming?.count ?? local.count }
        var additions: Int { newRows.count }
        var duplicates: Int { count - additions }
    }

    func reviewAppleFile(_ data: Data? = nil, vocals: VocalHistory) throws -> AppleFileReview {
        try Task.checkCancellation()
        guard let token = webRestoreToken else { throw ManualError.conflict }
        let incoming = try data.map(ManualBackup.decode)
        return try appleFilePlan(token: token, original: checkedAppleSource(), incoming: incoming, vocals: vocals)
    }

    private func checkedAppleSource() throws -> Data? {
        // Healthy device history may outgrow the portable format. Reject
        // the operation before any verification failure can hide local rows.
        guard local.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
        do {
            let original = try manual.applePreimage()
            let prior = try original.map(ManualBackup.decode) ?? []
            let rows = try device.backupScores() + prior
            guard Set(rows.map(\.id)).count == rows.count,
                  rows.sorted(by: Self.newestFirst) == local.sorted(by: Self.newestFirst)
            else { throw ManualError.conflict }
            return original
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            invalidateBackupCache()
            throw error
        }
    }

    private func invalidateBackupCache() {
        // Hide unverifiable imports. Never delete a file or publish an
        // independently changed row. Keep verified original device scores.
        storageError = true
        let verified = (try? device.backupScores()) ?? []
        let original = Dictionary(verified.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        local.removeAll { original[$0.id] != $0 }
    }

    private func appleFilePlan(
        token: UUID, original: Data?, incoming: [HistoryEntry]?, vocals: VocalHistory
    ) throws -> AppleFileReview {
        guard token == webRestoreToken else { throw ManualError.conflict }
        let rows = local.sorted(by: Self.newestFirst)
        guard !(incoming ?? rows).isEmpty else { throw ManualError.invalid }
        let combined = try ManualBackup.merge(rows, incoming ?? [])
        _ = try ManualBackup.encode(combined)
        try manual.rejectAccountIDs(in: combined)
        let additions = Array(combined.dropFirst(rows.count))
        if !additions.isEmpty {
            let ids = Set(additions.map(\.id))
            guard try manual.loadExchange() == exchange,
                  ids.isDisjoint(with: try vocals.verifiedRows().map(\.id)),
                  ids.isDisjoint(with: try vocals.attempts.publishedIDs()),
                  ids.isDisjoint(with: try attempts(for: .practice).publishedIDs()),
                  ids.isDisjoint(with: try attempts(for: .assessment).publishedIDs()),
                  try practicePause.load().map({ !ids.contains($0.id) }) ?? true
            else { throw ManualError.conflict }
            try verifyRestoredWeb()
            let keys = Set(ids.map(\.uuidString))
            try rejectFileOverlap(Array(keys))
            guard keys.isDisjoint(with: exchange.map(\.id)),
                  keys.isDisjoint(with: restoredSessions.map(\.id)) else { throw ManualError.conflict }
        }
        return AppleFileReview(token: token, local: rows, original: original, incoming: incoming, newRows: additions)
    }

    /// No suspension between source revalidation, publishing and updating the visible store.
    func confirmAppleFile(_ plan: AppleFileReview, vocals: VocalHistory) throws -> Data? {
        try Task.checkCancellation()
        guard plan.token == webRestoreToken else { throw ManualError.conflict }
        let current = try appleFilePlan(token: plan.token, original: checkedAppleSource(),
                                        incoming: plan.incoming, vocals: vocals)
        guard current.local == plan.local, current.original == plan.original,
              current.newRows == plan.newRows else { throw ManualError.conflict }
        if !plan.restoring { return try ManualBackup.encode(plan.local) }
        guard !plan.newRows.isEmpty else { return nil }
        let prior = try plan.original.map(ManualBackup.decode) ?? []
        do {
            try manual.commitAppleBackup(prior + plan.newRows, replacing: plan.original) {
                #if DEBUG && targetEnvironment(simulator)
                try afterFilePublication?()
                #endif
                try Task.checkCancellation()
                guard try (device.backupScores() + prior).sorted(by: Self.newestFirst) == plan.local,
                      try appleFilePlan(token: plan.token, original: plan.original,
                                        incoming: plan.incoming, vocals: vocals).local == plan.local
                else { throw ManualError.conflict }
                try Task.checkCancellation()
            }
        } catch ManualError.uncertain {
            invalidateBackupCache()
            throw ManualError.uncertain
        } catch {
            _ = try checkedAppleSource()
            throw error
        }
        local += plan.newRows
        return nil
    }
}

extension HistoryStore {
    var fileScope: UUID? { webRestoreToken != nil && !filesError && !filesRecoveryRequired ? answerScope : nil }
    var importedFileRows: [FilesLibrary.Row] { fileScope == nil ? [] : importedFiles.rows }

    private func checkedLibrary() throws -> FilesLibrary {
        do {
            guard !filesError, try manual.portableLibrary() == importedFiles else { throw ManualError.conflict }
            return importedFiles
        } catch {
            filesError = true
            throw error
        }
    }

    func rejectFileOverlap(_ ids: [String]) throws {
        try rejectVocalOverlap(ids)
        guard Set(ids).isDisjoint(with: try checkedLibrary().rows.map { $0.id.uuidString })
        else { throw ManualError.conflict }
    }

    func checkedFileRow(_ id: UUID) -> FilesLibrary.Row? {
        guard fileScope != nil else { return nil }
        return try? checkedLibrary().rows.first { $0.id == id }
    }

    func checkFileIDs(_ keys: Set<String>, vocals: VocalHistory) throws {
        try rejectVocalOverlap(Array(keys))
        guard fileScope != nil else { throw ManualError.conflict }
        try manual.rejectAccountKeys(Array(keys))
        let unused = try vocals.verifiedRows().map { $0.id.uuidString }
        let inProgress = try Set(vocals.attempts.publishedIDs())
            .union(attempts(for: .practice).publishedIDs())
            .union(attempts(for: .assessment).publishedIDs())
        guard keys.isDisjoint(with: unused), keys.isDisjoint(with: inProgress.map(\.uuidString)),
              try practicePause.load().map({ !keys.contains($0.id.uuidString) }) ?? true
        else { throw ManualError.conflict }
    }

    func fileSnapshot(includingAnswers: Bool, vocals: VocalHistory) throws -> FilesLibrary {
        _ = try checkedAppleSource()
        let prior = try checkedLibrary()
        let native = try local.map { score in
            let answers = includingAnswers ? try self.answers(for: score.mode).portableAnswer(for: score) : nil
            if answers != nil {
                // Never attach a stray sidecar to an imported summary.
                guard let data = PracticeDetailFolder.readComplete(device.file(score.id), maximum: 1024),
                      try ManualBackup.decodeScore(data) == score else { throw ManualError.conflict }
            }
            return FilesLibrary.Row(score: score, answers: answers)
        }
        let existing = prior.rows.map { FilesLibrary.Row(score: $0.score, answers: includingAnswers ? $0.answers : nil) }
        let result = FilesLibrary(rows: (native + existing).sorted { $0.id.uuidString < $1.id.uuidString })
        try checkFileIDs(Set(result.rows.map { $0.id.uuidString }), vocals: vocals)
        _ = try result.bytes()
        return result
    }

    func fileMerge(_ incoming: FilesLibrary, vocals: VocalHistory) throws -> FilesLibrary {
        let old = try checkedLibrary()
        _ = try checkedAppleSource()
        try verifyRestoredWeb()
        let keys = Set(incoming.rows.map { $0.id.uuidString })
        try checkFileIDs(keys, vocals: vocals)
        guard try manual.loadExchange() == exchange, keys.isDisjoint(with: exchange.map(\.id)),
              keys.isDisjoint(with: restoredSessions.map(\.id)) else { throw ManualError.conflict }
        let deviceScores = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        var merged = Dictionary(uniqueKeysWithValues: old.rows.map { ($0.id, $0) })
        for row in incoming.rows {
            if let original = deviceScores[row.id] {
                guard row.score == original else { throw ManualError.conflict }
                if let detail = row.answers {
                    guard try answers(for: original.mode).portableAnswer(for: original) == detail,
                          try device.load(row.id) == original else { throw ManualError.conflict }
                }
            } else if let prior = merged[row.id] {
                guard prior.score == row.score, row.answers == nil || row.answers == prior.answers
                else { throw ManualError.conflict }
            } else { merged[row.id] = row }
        }
        let next = FilesLibrary(rows: merged.values.sorted { $0.id.uuidString < $1.id.uuidString })
        guard local.count + next.rows.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
        _ = try next.bytes()
        return next
    }

    func commitFiles(_ next: FilesLibrary, from previous: FilesLibrary, scope: UUID,
                     vocals: VocalHistory, validate: () throws -> Void) throws {
        guard scope == fileScope, previous == importedFiles else { throw ManualError.conflict }
        do {
            try manual.commitPortable(next, replacing: previous) {
                #if DEBUG && targetEnvironment(simulator)
                try afterFilePublication?()
                #endif
                try Task.checkCancellation()
                try validate()
                guard scope == fileScope, previous == importedFiles else { throw ManualError.conflict }
                let keys = Set(next.rows.map { $0.id.uuidString })
                try checkFileIDs(keys, vocals: vocals)
                _ = try checkedAppleSource()
                try verifyRestoredWeb()
                guard keys.isDisjoint(with: local.map { $0.id.uuidString }),
                      keys.isDisjoint(with: restoredSessions.map(\.id)),
                      try manual.loadExchange() == exchange, keys.isDisjoint(with: exchange.map(\.id))
                else { throw ManualError.conflict }
            }
        } catch ManualError.uncertain {
            filesError = true
            throw ManualError.uncertain
        } catch {
            _ = try checkedLibrary()
            throw error
        }
        importedFiles = next
    }
}

extension HistoryStore {
    func reviewClear(_ category: ClearCategory, vocals: VocalHistory) throws -> ClearReview {
        ClearReview(try clearScope(category, vocals: vocals))
    }

    private func clearScope(_ category: ClearCategory, vocals: VocalHistory) throws -> ClearScope {
        guard let token = fileScope else { throw ClearIssue.busy }
        var plan = ClearScope(category: category, generation: token, vocalRevision: vocals.revision)
        let folder = root.appending(path: "manual")
        guard try !ClearFile.names(in: folder).contains(where: {
            $0.hasPrefix(".direction-") || $0.hasPrefix(".clear-")
        }) else { throw ClearIssue.recovery }
        let original = try checkedAppleSource()
        let legacy = try original.map(ManualBackup.decode) ?? []
        let imported = try checkedLibrary()
        switch category {
        case let .web(source, group):
            try includeWebClear(source, group, plan: &plan, vocals: vocals)
            return plan
        case .restoredVocal(let mode):
            let archive = try checkedVocalArchive()
            guard let snapshot = archive.snapshot else { throw ClearIssue.empty }
            try checkVocalTransfer(archive.records, including: archive.records, vocals: vocals)
            plan.files = [snapshot]
            for row in archive.records.rows where row.mode == mode {
                plan.ids.insert(row.id)
                plan.trials += row.trials.count
                plan.removedScores += 1
            }
        case .vocal(let mode):
            try vocals.includeVocal(mode, in: &plan)
            guard plan.ids.isDisjoint(with: local.map(\.id)),
                  plan.ids.isDisjoint(with: imported.rows.map(\.id)) else { throw ClearIssue.protected }
        case let .direction(source, mode, detailsOnly):
            switch source {
            case .device:
                let importedIDs = Set(legacy.map(\.id))
                let rows = local.filter { $0.mode == mode && !importedIDs.contains($0.id) }
                    .sorted { $0.id.uuidString < $1.id.uuidString }
                try answers(for: mode).includeAnswers(for: rows, in: &plan)
                if detailsOnly {
                    for row in rows where plan.ids.contains(row.id) {
                        let file = try ClearFile(device.file(row.id), maximum: 1024)
                        guard try ManualBackup.decodeScore(file.verified()) == row else { throw ClearIssue.changed }
                        plan.retainedScores.append(file)
                    }
                } else {
                    for row in rows {
                        let item = try ClearFile(device.file(row.id), maximum: 1024)
                        guard try ManualBackup.decodeScore(item.verified()) == row else { throw ClearIssue.changed }
                        plan.files.append(item)
                        plan.ids.insert(row.id)
                    }
                    plan.removedScores = rows.count
                }
            case .scores:
                guard !detailsOnly, let original else { throw ClearIssue.empty }
                let item = try ClearFile(folder.appending(path: ManualBackup.filename), maximum: ManualBackup.limit)
                guard try item.verified() == original else { throw ClearIssue.changed }
                plan.files = [item]
                plan.ids = Set(legacy.filter { $0.mode == mode }.map(\.id))
                plan.removedScores = plan.ids.count
            case .files:
                guard !imported.rows.isEmpty else { throw ClearIssue.empty }
                let item = try ClearFile(folder.appending(path: FilesLibrary.filename), maximum: ManualBackup.limit)
                guard try FilesLibrary.decode(item.verified()) == imported else { throw ClearIssue.changed }
                plan.files = [item]
                for row in imported.rows where row.score.mode == mode {
                    if let answers = row.answers {
                        plan.answerSets += 1
                        plan.conditions += 1
                        plan.trials += answers.trials.count
                        plan.ids.insert(row.id)
                    }
                    if !detailsOnly {
                        plan.ids.insert(row.id)
                        plan.removedScores += 1
                    }
                }
            }
            guard plan.ids.isDisjoint(with: try vocals.verifiedRows().map(\.id)) else { throw ClearIssue.protected }
        }
        guard !plan.ids.isEmpty else { throw ClearIssue.empty }
        try checkClearIsolation(plan, vocals: vocals)
        return plan
    }

    private func checkClearIsolation(_ plan: ClearScope, vocals: VocalHistory) throws {
        let excluded: DirectionMode?
        if case let .direction(.device, mode, _) = plan.category { excluded = mode }
        else { excluded = nil }
        try checkReservedIDs(plan.ids, vocals: vocals, excludingAnswers: excluded)
    }

    private func rejectAccountFiles(_ keys: Set<String>) throws {
        for name in try ClearFile.names(in: root) where name.hasPrefix("cache-") || name.hasPrefix("pending-") {
            let reserved = try ClearFile.names(in: root.appending(path: name))
            guard reserved.allSatisfy({ !keys.contains(ExchangeRow.key(($0 as NSString).deletingPathExtension)) })
            else { throw ClearIssue.protected }
        }
    }

    private func checkReservedIDs(_ ids: Set<UUID>, vocals: VocalHistory,
                                  excludingAnswers: DirectionMode? = nil,
                                  clearingWeb keysToClear: Set<String>? = nil) throws {
        // Never leave a matching answer in the wrong folder, including one
        // that could attach to a subsequent import or a reused UUID.
        let selected = Set(ids.map { $0.uuidString + ".JSON" })
        for mode in DirectionMode.allCases {
            if excludingAnswers == mode { continue }
            guard try selected.isDisjoint(with: ClearFile.names(in: answers(for: mode).url).map { $0.uppercased() })
            else { throw ClearIssue.protected }
        }
        // Web category removal pins both Web files separately, including
        // the temporary state during its reversible swap.
        if keysToClear == nil { try verifyRestoredWeb() }
        let keys = keysToClear ?? Set(ids.map(\.uuidString))
        try rejectAccountFiles(keys)
        guard try manual.loadExchange() == exchange,
              keys.isDisjoint(with: exchange.map(\.id)),
              keysToClear != nil || keys.isDisjoint(with: restoredSessions.map(\.id)),
              ids.isDisjoint(with: try vocals.attempts.publishedIDs()),
              ids.isDisjoint(with: try attempts(for: .practice).publishedIDs()),
              ids.isDisjoint(with: try attempts(for: .assessment).publishedIDs()),
              try practicePause.load().map({ !ids.contains($0.id) }) ?? true
        else { throw ClearIssue.protected }
    }

    func commitClear(_ plan: ClearScope, vocals: VocalHistory) throws {
        guard plan.generation == fileScope, try clearScope(plan.category, vocals: vocals) == plan,
              let first = plan.files.first else { throw ClearIssue.changed }
        let before = try manual.applePreimage()
        let imports = try before.map(ManualBackup.decode) ?? []
        let importedIDs = Set(imports.map(\.id))
        let native = local.filter { !importedIDs.contains($0.id) }
        guard imports.sorted(by: Self.newestFirst) == local.filter({ importedIDs.contains($0.id) }).sorted(by: Self.newestFirst)
        else { throw ClearIssue.changed }
        func validate() throws {
            #if DEBUG && targetEnvironment(simulator)
            try afterFilePublication?()
            #endif
            try Task.checkCancellation()
            guard plan.generation == fileScope, vocals.revision == plan.vocalRevision else { throw ClearIssue.changed }
        }
        func checkPublication() throws {
            try validate()
            try checkClearIsolation(plan, vocals: vocals)
            let expected: [HistoryEntry]
            if case .direction(.device, let mode, let detailsOnly) = plan.category {
                guard try ClearFile.names(in: answers(for: mode).url).isEmpty else { throw ClearIssue.changed }
                expected = detailsOnly ? native : native.filter { !plan.ids.contains($0.id) }
                for file in plan.retainedScores {
                    guard (try? file.verified()) != nil else { throw ClearIssue.changed }
                }
            } else { expected = native }
            guard try device.backupScores().sorted(by: Self.newestFirst) == expected.sorted(by: Self.newestFirst)
            else { throw ClearIssue.changed }
            // The file being swapped is checked by ClearFile.replace itself.
            switch plan.category {
            case .direction(.scores, _, _): _ = try checkedLibrary()
            case .direction(.files, _, _):
                guard try manual.applePreimage() == before else { throw ClearIssue.changed }
            default:
                _ = try checkedLibrary()
                guard try manual.applePreimage() == before else { throw ClearIssue.changed }
            }
            if case .direction = plan.category {
                guard plan.ids.isDisjoint(with: try vocals.verifiedRows().map(\.id)) else { throw ClearIssue.protected }
            }
        }
        try Task.checkCancellation()
        defer { practiceDetailsRevision = UUID() }
        do {
            switch plan.category {
            case .web(let source, _):
                try clearWeb(plan, source: source, target: first, vocals: vocals, validate: validate)
            case .restoredVocal(let mode):
                let prior = try checkedVocalArchive()
                let retained = VocalFiles(.restored, prior.records.rows.filter { $0.mode != mode })
                try publishVocal(retained, prior: prior, scope: plan.generation, vocals: vocals,
                                 revision: plan.vocalRevision, including: prior.records)
            case .vocal:
                try vocals.clearVocal(plan, validate: checkPublication)
            case .direction(.device, _, _):
                var remaining = plan.files.count
                try ClearFile.erase(plan.files) {
                    remaining -= 1
                    if remaining == 0 { try checkPublication() }
                    else { try validate() }
                }
                if plan.removedScores > 0 { local.removeAll { plan.ids.contains($0.id) } }
            case .direction(.scores, _, _):
                let old = try ManualBackup.decode(first.verified())
                let retained = old.filter { !plan.ids.contains($0.id) }
                try first.replace(with: ManualBackup.encode(retained), validate: checkPublication)
                local.removeAll { plan.ids.contains($0.id) }
            case .direction(.files, _, let detailsOnly):
                let retained = FilesLibrary(rows: importedFiles.rows.compactMap { row in
                    guard plan.ids.contains(row.id) else { return row }
                    return detailsOnly ? .init(score: row.score, answers: nil) : nil
                })
                try first.replace(with: retained.bytes(), validate: checkPublication)
                importedFiles = retained
            }
            generation = UUID()
            answerEpoch = UUID()
        } catch ManualError.uncertain {
            filesRecoveryRequired = true
            switch plan.category {
            case .direction(.device, _, _), .direction(.scores, _, _): invalidateBackupCache()
            case .direction(.files, _, _): filesError = true
            case .web: invalidateRestoredWeb()
            case .vocal, .restoredVocal: break
            }
            throw ClearIssue.recovery
        } catch {
            // Compensation only owns deleted files. A different file might
            // have changed independently while the operation was in flight.
            _ = try? checkedAppleSource()
            _ = try? checkedLibrary()
            throw error
        }
    }
}

extension HistoryStore {
    var vocalFileScope: UUID? { vocalArchiveFailed ? nil : fileScope }
    var hasRestoredVocal: Bool { vocalFileScope != nil && !vocalIDs.isEmpty }

    private func indexVocal(_ archive: VocalArchive) {
        vocalIDs = Set(archive.records.rows.map(\.id))
        vocalStamp = archive.snapshot
        vocalRevision = UUID()
    }

    // Reverse collisions are checked by identity only. A provider or an
    // unrelated import never needs the actual vocal measurements.
    private func rejectVocalOverlap(_ ids: [String]) throws {
        guard !ids.isEmpty else { return }
        let url = root.appending(path: "manual").appending(path: VocalArchive.filename)
        do {
            let current: ClearFile?
            do { current = try ClearFile(url, maximum: VocalFiles.limit) }
            catch ManualError.missing { current = nil }
            guard current == vocalStamp, !vocalArchiveFailed else { throw ManualError.conflict }
        } catch {
            vocalArchiveFailed = true
            throw error
        }
        guard vocalIDs.isDisjoint(with: ids.compactMap(UUID.init(uuidString:))) else { throw ManualError.conflict }
    }

    // A completed session can still be on screen after its original summary
    // was cleared and the exported copy restored from another window.
    func saveVocal(_ summary: VocalSummary, vocals: VocalHistory) -> Bool {
        do { try rejectVocalOverlap([summary.id.uuidString]) }
        catch { return false }
        return vocals.save(summary)
    }

    func checkedVocalArchive() throws -> VocalArchive {
        guard vocalFileScope != nil else { throw VocalFileIssue.stale }
        do {
            let saved = try VocalArchive(root: root)
            guard saved.snapshot == vocalStamp else { throw VocalFileIssue.stale }
            return saved
        } catch {
            vocalArchiveFailed = true
            throw error
        }
    }

    func restoredVocalRows(vocals: VocalHistory) throws -> [VocalFileRow] {
        let saved = try checkedVocalArchive()
        try checkVocalTransfer(saved.records, including: saved.records, vocals: vocals)
        return saved.records.rows.sorted { $0.date > $1.date }
    }

    func checkVocalTransfer(_ next: VocalFiles, including file: VocalFiles, vocals: VocalHistory) throws {
        guard vocalFileScope != nil else { throw VocalFileIssue.stale }
        _ = try checkedAppleSource()
        let apple = try checkedLibrary()
        let native = try vocals.backupSource()
        let ids = Set(next.rows.map(\.id)).union(file.rows.map(\.id))
        guard ids.isDisjoint(with: local.map(\.id)),
              ids.isDisjoint(with: apple.rows.map(\.id)),
              Set(next.rows.map(\.id)).union(vocalIDs).isDisjoint(with: native.map(\.id))
        else { throw ManualError.conflict }
        try checkReservedIDs(ids, vocals: vocals)
    }

    func publishVocal(_ next: VocalFiles, prior: VocalArchive, scope: UUID,
                      vocals: VocalHistory, revision: UUID, including file: VocalFiles) throws {
        guard scope == vocalFileScope, try checkedVocalArchive() == prior,
              revision == vocals.revision else { throw VocalFileIssue.stale }
        let bytes = try next.bytes()
        func verify() throws {
            #if DEBUG && targetEnvironment(simulator)
            try afterFilePublication?()
            #endif
            try Task.checkCancellation()
            guard scope == vocalFileScope, revision == vocals.revision else { throw VocalFileIssue.stale }
            try checkVocalTransfer(next, including: file, vocals: vocals)
        }
        do {
            if let snapshot = prior.snapshot {
                try snapshot.replace(with: bytes, validate: verify)
            } else {
                try manual.createVocalLibrary(bytes, verify: verify)
            }
            guard let saved = try? VocalArchive(root: root), saved.records == next else { throw ManualError.uncertain }
            indexVocal(saved)
        } catch {
            // A compensating swap can update ctime. Only accept the original
            // inode and verified original payload, never a different writer.
            guard error as? ManualError != .uncertain,
                  let restored = try? VocalArchive(root: root), restored.records == prior.records,
                  restored.snapshot?.stamp.inode == prior.snapshot?.stamp.inode,
                  restored.snapshot?.stamp.device == prior.snapshot?.stamp.device else {
                vocalArchiveFailed = true
                filesRecoveryRequired = true
                throw ManualError.uncertain
            }
            indexVocal(restored)
            throw error
        }
    }
}

extension HistoryStore {
    // Shared between the Web history exporter and combined Web Files backup.
    // A live system picker already owns the bytes, so defer category removal.
    func beginWebExport() throws -> WebExportLease {
        guard webRestoreToken != nil, webExportLease == nil else { throw ClearIssue.busy }
        let lease = WebExportLease()
        webExportLease = lease
        return lease
    }

    private func webSnapshot(_ source: WebRestoreArchive) throws -> ClearFile? {
        do {
            return try source.snapshot(in: root.appending(path: "manual"), expecting: sessions(in: source))
        } catch {
            invalidateRestoredWeb()
            throw error
        }
    }

    private func checkWebIsolation(_ plan: ClearScope, vocals: VocalHistory) throws {
        guard webExportLease == nil else { throw ClearIssue.busy }
        guard plan.webRevision == restoreRevision, plan.generation == fileScope,
              plan.vocalRevision == vocals.revision else { throw ClearIssue.changed }
        // Only true UUIDs can alias Apple records. Never case-fold an opaque
        // Web ID or turn it into a filename, even when it contains dots.
        let ids = Set(plan.webKeys.compactMap(UUID.init(uuidString:)))
        try rejectVocalOverlap(Array(plan.webKeys))
        _ = try checkedAppleSource()
        guard ids.isDisjoint(with: local.map(\.id)),
              ids.isDisjoint(with: try checkedLibrary().rows.map(\.id)),
              ids.isDisjoint(with: try vocals.verifiedRows().map(\.id)) else { throw ClearIssue.protected }
        try checkReservedIDs(ids, vocals: vocals, clearingWeb: plan.webKeys)
    }

    private func includeWebClear(_ source: WebRestoreArchive, _ group: WebClearGroup,
                                 plan: inout ClearScope, vocals: VocalHistory) throws {
        guard source.clearGroups.contains(group) else { throw ClearIssue.protected }
        let chosen = try webSnapshot(source)
        let other = try webSnapshot(source.sibling)
        guard let chosen else { throw ClearIssue.empty }
        plan.files = [chosen]
        if let other { plan.retainedScores = [other] }
        plan.webRevision = restoreRevision
        let all = restoredSessions
        guard Set(all.map(\.id)).count == all.count else { throw ClearIssue.protected }
        try plan.includeWeb(sessions(in: source), matching: group)
        try checkWebIsolation(plan, vocals: vocals)
    }

    private func clearWeb(_ plan: ClearScope, source: WebRestoreArchive, target: ClearFile,
                          vocals: VocalHistory, validate: () throws -> Void) throws {
        let remaining = sessions(in: source).filter { !plan.webKeys.contains($0.id) }
        let bytes = try source.clearBytes(remaining)
        let directions = source == .direction ? try source.directions(remaining) : []
        do {
            try target.replace(with: bytes) {
                try validate()
                try checkWebIsolation(plan, vocals: vocals)
                guard try webSnapshot(source.sibling) == plan.retainedScores.first else { throw ClearIssue.changed }
            }
        } catch {
            // Confirm the old projections still describe disk after rollback.
            // A different writer or broken source must not leave cached details.
            _ = try? webSnapshot(source)
            _ = try? webSnapshot(source.sibling)
            throw error
        }
        switch source {
        case .direction: restoredDirections = directions
        case .sessions: restoredMixed = remaining
        }
        restoreRevision = UUID()
    }
}

extension HistoryStore {
    struct EvidenceStamp: Equatable {
        let scope, details, restored, sources: UUID
    }

    var evidenceStamp: EvidenceStamp? {
        guard let scope = fileScope, scoped.isEmpty else { return nil }
        return EvidenceStamp(scope: scope, details: practiceDetailsRevision, restored: restoreRevision,
                             sources: sourceRevision)
    }

    enum EvidenceFilter: Equatable {
        case device(HistorySelection)
        case web(RestoredFilters)
    }

    /// One deliberate, read-only operation on the same actor as restore, account changes and clearing.
    func fixedEvidence(_ filter: EvidenceFilter, calendar: Calendar, stamp: EvidenceStamp) throws -> FixedEvidence {
        guard stamp == evidenceStamp else { throw ManualError.conflict }
        // A second archive may have been replaced since launch without touching the
        // in-process revision. Recheck all Direction sources before using their IDs.
        try verifyRestoredWeb()
        let library = try checkedLibrary()
        guard try manual.loadExchange() == exchange else { throw ManualError.conflict }
        let legacy = try manual.applePreimage().map(ManualBackup.decode) ?? []
        let result: FixedEvidence
        let ids: Set<String>
        switch filter {
        case .device(let selection):
            let selected = local.filter {
                $0.mode == .assessment &&
                selection.matches(mode: $0.mode, level: $0.level, date: $0.completedAt, in: calendar)
            }
            ids = Set(selected.map { $0.id.uuidString })
            guard ids.isDisjoint(with: restoredSessions.map(\.id)) else { throw ManualError.conflict }
            result = try FixedEvidence.device(selected, scores: device, answers: answers(for: .assessment),
                                              imported: Set(legacy.map(\.id)))
        case .web(let filters):
            var report = FixedEvidence()
            var seen = Set<String>()
            for archive in [WebRestoreArchive.direction, .sessions] {
                let rows = filters.rows(sessions(in: archive), calendar: calendar)
                for case .direction(let row) in rows where row.mode == .assessment {
                    guard seen.insert(row.id).inserted else { throw ManualError.conflict }
                }
                try report.includeWeb(rows, archive: archive)
            }
            guard seen.isDisjoint(with: local.map({ $0.id.uuidString })),
                  seen.isDisjoint(with: legacy.map({ $0.id.uuidString })) else { throw ManualError.conflict }
            // Never construct a filename from an opaque Web ID.
            let uuidKeys = Set(seen.compactMap(UUID.init(uuidString:)))
            if !uuidKeys.isEmpty {
                for name in try ClearFile.names(in: device.url) {
                    if let id = UUID(uuidString: ExchangeRow.key((name as NSString).deletingPathExtension)),
                       uuidKeys.contains(id) { throw ManualError.conflict }
                }
            }
            ids = seen
            result = report
        }
        guard ids.isDisjoint(with: exchange.map(\.id)),
              ids.isDisjoint(with: library.rows.map { $0.id.uuidString }),
              ids.isDisjoint(with: try attempts(for: .assessment).publishedIDs().map(\.uuidString))
        else { throw ManualError.conflict }
        try rejectAccountFiles(ids)
        guard stamp == evidenceStamp else { throw ManualError.conflict }
        return result
    }
}
