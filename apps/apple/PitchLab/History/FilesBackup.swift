import Foundation
import PitchLabCore

/// A separate, device-only destination. Imported answers never become playback
/// evidence, account rows, provider payloads or native training observations.
struct FilesLibrary: Codable, Equatable {
    static let filename = "imported-direction-v2.json"
    struct Row: Codable, Equatable, Identifiable {
        let score: HistoryEntry
        let answers: PracticeDetailFolder.Receipt?
        var id: UUID { score.id }
    }
    let rows: [Row]

    func bytes() throws -> Data {
        guard rows.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
        guard Set(rows.map(\.id)).count == rows.count else { throw ManualError.conflict }
        var modes = [DirectionMode: Int]()
        for row in rows {
            guard let answers = row.answers else { continue }
            let mode = row.score.mode
            modes[mode, default: 0] += 1
            guard modes[mode, default: 0] <= PracticeDetailFolder.limit else { throw ManualError.tooLarge }
            guard answers.verified(for: row.score) != nil else { throw ManualError.invalid }
        }
        return try FilesBackup.canonical(self)
    }

    static func decode(_ bytes: Data) throws -> Self {
        guard bytes.count <= ManualBackup.limit else { throw ManualError.tooLarge }
        let library = try JSONDecoder().decode(Self.self, from: bytes)
        guard try library.bytes() == bytes else { throw ManualError.invalid }
        return library
    }
}

extension ManualArchive {
    func portableLibrary() throws -> FilesLibrary {
        let path = root.appending(path: "manual").appending(path: FilesLibrary.filename)
        do { return try FilesLibrary.decode(DirectionFileInput.verifiedBytes(path, cancellable: false)) }
        catch ManualError.missing { return FilesLibrary(rows: []) }
    }
}

enum FilesIssue: Error { case interrupted, traces, preferences, permission, unsupported }

/// Never synthesize Web timestamps, trials or protocol fields from a score.
enum FilesBackup: Equatable {
    typealias Settings = WebFileInspection.Settings
    case apple(Settings, FilesLibrary)
    case web(Settings, [WebSession])

    private struct Native: Codable {
        var format = "pitchlab-apple-files"
        var version = 2
        let settings: Settings
        let library: FilesLibrary
    }

    var settings: Settings {
        switch self {
        case .apple(let value, _), .web(let value, _): value
        }
    }

    var name: String {
        switch self {
        case .apple: "pitchlab-apple-files.json"
        case .web: "pitchlab-web-backup.json"
        }
    }

    var count: Int {
        switch self {
        case .apple(_, let library): library.rows.count
        case .web(_, let sessions): sessions.count
        }
    }

    var detailed: Int {
        switch self {
        case .apple(_, let library): library.rows.count { $0.answers != nil }
        case .web(_, let sessions): sessions.count
        }
    }

    var vocalCount: Int {
        if case .web(_, let rows) = self { return rows.count(where: \.isVocal) }
        return 0
    }

    static func canonical(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let bytes = try encoder.encode(value)
        guard bytes.count <= ManualBackup.limit else { throw ManualError.tooLarge }
        return bytes
    }

    static func read(_ bytes: Data) throws -> Self {
        guard bytes.count <= ManualBackup.limit else { throw ManualError.tooLarge }
        if let file = try? JSONDecoder().decode(Native.self, from: bytes) {
            guard file.format == "pitchlab-apple-files", file.version == 2,
                  try canonical(file) == bytes else { throw FilesIssue.unsupported }
            try file.settings.validate()
            _ = try file.library.bytes()
            return .apple(file.settings, file.library)
        }
        let inspection = try WebFileInspection(bytes: bytes)
        guard let settings = inspection.preferences else { throw FilesIssue.unsupported }
        guard !inspection.hasInterruptedRounds else { throw FilesIssue.interrupted }
        let rows = inspection.practices + inspection.assessments == 0 ? [] : try WebFileInspection.sessions(bytes).rows
        guard rows.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
        guard rows.allSatisfy({ $0.traceCount == 0 }) else { throw FilesIssue.traces }
        return .web(settings, rows)
    }

    func bytes() throws -> Data {
        try settings.validate()
        let data: Data
        switch self {
        case .apple(let prefs, let library):
            _ = try library.bytes()
            data = try Self.canonical(Native(settings: prefs, library: library))
        case .web(let prefs, let rows):
            guard rows.count <= ManualBackup.maxEntries else { throw ManualError.tooLarge }
            guard rows.allSatisfy({ $0.traceCount == 0 }) else { throw FilesIssue.traces }
            let v = rows.contains(where: \.isVocal) ? 2 : 1
            let records = rows.map(\.source).joined(separator: ",")
            let text = #"{"schemaVersion":\#(v),"syncVersion":\#(v),"sessions":[\#(records)],"# +
                #""settings":{"theme":"\#(prefs.theme.rawValue)","volume":\#(prefs.volume),"difficulty":\#(prefs.difficulty),"solfege":\#(prefs.solfege),"target":\#(prefs.target)}}"#
            data = Data(text.utf8)
        }
        guard try Self.read(data) == self else { throw ManualError.invalid }
        return data
    }
}

extension WebFileInspection.Settings {
    func validate() throws {
        guard (1...100).contains(volume), (60...100).contains(target), DirectionRound.levels.contains(difficulty)
        else { throw FilesIssue.preferences }
    }

    init(current values: WebPreferenceReview.Values) throws {
        guard let theme = Theme(rawValue: values.theme.rawValue), (0.01...1).contains(values.volume),
              abs((values.volume * 100).rounded() - values.volume * 100) < 1e-10 else {
            throw FilesIssue.preferences
        }
        self.init(theme: theme, volume: Int((values.volume * 100).rounded()), difficulty: values.difficulty,
                  solfege: values.solfege, target: values.goal)
        try validate()
    }
}

extension WebPreferenceReview.Values {
    /// A fallback for a missing key is legitimate. A malformed stored value
    /// must never be silently normalized in a portable backup.
    init(verified defaults: UserDefaults) throws {
        self.init(defaults)
        for key in ["volume", DirectionSetup.preferenceKey, DirectionPracticeGoal.preferenceKey, "appearance", "solfege"]
            where defaults.object(forKey: key) != nil {
            guard matches(key, in: defaults) else { throw FilesIssue.preferences }
        }
        _ = try FilesBackup.Settings(current: self)
    }

    /// Require an actual value of the right type. Failed decoding to a fallback
    /// must never count as proof of publication or as permission to overwrite.
    func matches(_ key: String, in defaults: UserDefaults) -> Bool {
        let value = defaults.object(forKey: key)
        if key == "appearance" { return value as? String == theme.rawValue }
        guard let number = value as? NSNumber else { return false }
        if key == "solfege" { return CFGetTypeID(number) == CFBooleanGetTypeID() && number.boolValue == solfege }
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return false }
        switch key {
        case "volume": return number.doubleValue == volume
        case DirectionSetup.preferenceKey: return number.doubleValue == Double(difficulty)
        case DirectionPracticeGoal.preferenceKey: return number.doubleValue == Double(goal)
        default: return false
        }
    }

    func applying(_ settings: FilesBackup.Settings) throws -> Self {
        guard let appearance = PitchAppearance(rawValue: settings.theme.rawValue) else { throw FilesIssue.preferences }
        var result = self
        result.theme = appearance
        if abs(volume - Double(settings.volume) / 100) > 1e-12 { result.volume = Double(settings.volume) / 100 }
        result.goal = settings.target
        result.difficulty = settings.difficulty
        result.solfege = settings.solfege
        return result
    }
}

/// A one-use review of immutable bytes, with a distinct grant for sensitive
/// details. No suspension between revalidation and verified publication.
@MainActor
final class FilesReview: Identifiable {
    enum Profile { case apple, web }
    let id = UUID()
    let file: FilesBackup
    let restoring: Bool
    let additions: Int
    let changedSettings: Int
    // Same verified snapshot used by confirm. Never reread defaults for the preview.
    let previousSettings: FilesBackup.Settings?

    enum RestoreEffect: Equatable {
        case unchanged, settingsOnly, appleRounds, webRounds
    }

    var restoreEffect: RestoreEffect? {
        guard restoring else { return nil }
        guard additions > 0 else { return changedSettings > 0 ? .settingsOnly : .unchanged }
        switch file {
        case .apple: return .appleRounds
        case .web: return .webRounds
        }
    }
    private let history: HistoryStore
    private let vocals: VocalHistory
    private let store: WebPreferenceReview.Store
    private let before: WebPreferenceReview.Values
    private let scope: UUID
    private let prior: FilesLibrary
    private let next: FilesLibrary?
    private let web: WebRestoreReview?
    private let revision: UUID
    private let includeDetails: Bool
    private var live = true

    func cancel() { live = false }

    private static func snapshot(
        _ profile: Profile, details: Bool, history: HistoryStore, vocals: VocalHistory,
        values: WebPreferenceReview.Values
    ) throws -> FilesBackup {
        let settings = try FilesBackup.Settings(current: values)
        switch profile {
        case .apple:
            return .apple(settings, try history.fileSnapshot(includingAnswers: details, vocals: vocals))
        case .web:
            let rows = details ? history.restoredSessions : []
            if details {
                guard !rows.isEmpty else { throw ManualError.missing }
                _ = try history.checkRestore(rows, token: try requiredToken(history), vocals: vocals)
                try history.checkFileIDs(Set(rows.map(\.id)), vocals: vocals)
            }
            return .web(settings, rows)
        }
    }

    private static func requiredToken(_ history: HistoryStore) throws -> UUID {
        guard let token = history.webRestoreToken else { throw ManualError.conflict }
        return token
    }

    init(history: HistoryStore, vocals: VocalHistory, store: WebPreferenceReview.Store,
         restoring data: Data? = nil, exporting profile: Profile = .apple, details: Bool = false) throws {
        try Task.checkCancellation()
        guard let scope = history.fileScope else { throw ManualError.conflict }
        self.scope = scope
        self.history = history
        self.vocals = vocals
        self.store = store
        before = try WebPreferenceReview.Values(verified: store.defaults)
        revision = history.restoreRevision
        includeDetails = details
        restoring = data != nil
        prior = FilesLibrary(rows: history.importedFileRows)
        if let data {
            previousSettings = try FilesBackup.Settings(current: before)
            file = try FilesBackup.read(data)
            changedSettings = try before.differences(to: before.applying(file.settings)).count
            switch file {
            case .apple(_, let library):
                let result = try history.fileMerge(library, vocals: vocals)
                next = result
                additions = result.rows.count - prior.rows.count
                web = nil
            case .web(_, let rows):
                try history.checkFileIDs(Set(rows.map(\.id)), vocals: vocals)
                let plan = rows.isEmpty ? nil : try WebRestoreReview(source: WebRestoreSource(bytes: data),
                    history: history, token: Self.requiredToken(history), vocals: vocals)
                web = plan
                additions = plan?.additions ?? 0
                next = nil
            }
        } else {
            previousSettings = nil
            file = try Self.snapshot(profile, details: details, history: history, vocals: vocals, values: before)
            _ = try file.bytes()
            changedSettings = 0
            additions = 0
            web = nil
            next = nil
        }
    }

    func confirm(allowingDetails grant: UUID? = nil) throws -> Data? {
        try Task.checkCancellation()
        guard live, history.fileScope == scope, history.restoreRevision == revision,
              history.importedFileRows == prior.rows, try WebPreferenceReview.Values(verified: store.defaults) == before
        else { throw ManualError.conflict }
        live = false
        guard file.detailed == 0 || grant == id else { throw FilesIssue.permission }
        if !restoring {
            let profile: Profile
            switch file {
            case .apple: profile = .apple
            case .web: profile = .web
            }
            guard try Self.snapshot(profile, details: includeDetails, history: history,
                                    vocals: vocals, values: before) == file else { throw ManualError.conflict }
            return try file.bytes()
        }

        switch file {
        case .apple(_, let library):
            guard try history.fileMerge(library, vocals: vocals) == next else { throw ManualError.conflict }
        case .web(_, let rows):
            if let web, try !web.matchesCurrentSources(in: history) { throw ManualError.conflict }
            try history.checkFileIDs(Set(rows.map(\.id)), vocals: vocals)
        }

        // Update only the five supported preferences, inside the file swap's
        // rollback window. A late file failure also compensates this publication.
        let target = try before.applying(file.settings)
        let edits = before.differences(to: target)
        var attempted = false
        func publishSettings() throws {
            try Task.checkCancellation()
            guard scope == history.fileScope, history.restoreRevision == revision,
                  try WebPreferenceReview.Values(verified: store.defaults) == before else { throw ManualError.conflict }
            if let web { try web.checkOtherSources(in: history) }
            if !edits.isEmpty {
                guard !edits.keys.contains(where: store.isForced) else { throw ManualError.conflict }
                attempted = true
                store.publish(edits)
            }
            try Task.checkCancellation()
            guard scope == history.fileScope, history.restoreRevision == revision,
                  try WebPreferenceReview.Values(verified: store.defaults) == target,
                  edits.keys.allSatisfy({ target.matches($0, in: store.defaults) })
            else { throw ManualError.conflict }
            if let web { try web.checkOtherSources(in: history) }
        }
        do {
            if additions == 0 { try publishSettings() }
            else if let next {
                try history.commitFiles(next, from: prior, scope: scope, vocals: vocals, validate: publishSettings)
            } else if let web {
                _ = try web.confirm(in: history, validatePublication: publishSettings)
            } else { throw ManualError.invalid }
        } catch {
            // Compensate only keys whose typed value is still ours. A
            // malformed value, a missing key or a managed edit is not ours.
            if attempted {
                let rollback = target.differences(to: before).filter { key, _ in
                    !store.isForced(key) && target.matches(key, in: store.defaults)
                }
                if !rollback.isEmpty { store.publish(rollback) }
            }
            let verified = !attempted || ((try? WebPreferenceReview.Values(verified: store.defaults)) == before &&
                edits.keys.allSatisfy { before.matches($0, in: store.defaults) })
            if !verified || (error as? ManualError) == .uncertain {
                history.requireFilesRecovery()
                throw ManualError.uncertain
            }
            throw error
        }
        return nil
    }
}
