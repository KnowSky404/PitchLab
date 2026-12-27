import Foundation
import Observation
import PitchLabCore

/// Explicitly saved completed summaries only. Not an exchange or CloudKit model.
struct VocalSummary: Codable, Equatable, Identifiable {
    enum Mode: String, Codable { case control, guided, delayed, unassisted }
    enum Outcome: String, Codable { case success, failure, unmeasurable }
    struct Trial: Codable, Equatable {
        let outcome: Outcome
        let coverage: Double
        var targetHz: Double?
        var replayed = false
        var changeCents: Double?
        var turnCents: Double?
        var consistency: Double?
        var sdCents: Double?
        var finalCents: Double?
        var meanAbsoluteCents: Double?
        var longestMs: Double?

        // Validate only invariants recoverable from a summary. Never
        // reconstruct missing observations or re-score a control motion.
        var plausible: Bool {
            let span = 1200 * log2(PitchDetector.maxHz / PitchDetector.minHz) + 1e-8
            guard (0...1).contains(coverage), (coverage > 0) == (sdCents != nil),
                  sdCents.map({ (0...span).contains($0) }) ?? true,
                  coverage >= VocalResponseTrace.minCoverage || outcome == .unmeasurable else { return false }
            return [changeCents, turnCents, finalCents, meanAbsoluteCents].allSatisfy { value in
                value.map { coverage > 0 && abs($0) <= span } ?? true
            }
        }

        func fits(_ motion: VocalControl.Motion, observedDirection: Bool? = nil) -> Bool {
            let turn = motion == .arch || motion == .dip
            guard targetHz == nil, !replayed, longestMs == nil,
                  finalCents == nil, meanAbsoluteCents == nil, turn || turnCents == nil,
                  consistency.map({ coverage > 0 && (0...1).contains($0) }) ?? true else { return false }
            guard outcome != .unmeasurable else { return true }
            guard let changeCents, let consistency, let sdCents, !turn || turnCents != nil else { return false }
            // For turns the original end-to-pivot offset can differ by
            // floating-point roundoff when recovered from two deltas.
            let margin: Double
            switch motion {
            case .up: margin = changeCents - 80
            case .down: margin = -changeCents - 80
            case .steady: margin = 35 - sdCents
            case .arch, .dip:
                guard let turnCents else { return false }
                let sign: Double = motion == .arch ? 1 : -1
                margin = min(sign * turnCents, sign * (turnCents - changeCents)) - 80
            }
            if let observedDirection {
                guard (outcome == .success) == (observedDirection && consistency >= 0.65) else { return false }
                if turn, let pivot = turnCents {
                    // The first delta was stored directly. Only the second is
                    // reconstructed and can straddle the threshold by rounding.
                    let sign = motion == .arch ? 1.0 : -1.0
                    let second = (pivot - changeCents) * sign
                    let rounding = 4 * max(80.0, abs(pivot), abs(changeCents)).ulp
                    if pivot * sign < 80 || abs(second - 80) > rounding {
                        guard observedDirection == (margin >= 0) else { return false }
                    }
                } else if observedDirection != (margin >= 0) { return false }
            }
            if consistency < 0.65 { return outcome == .failure }
            if turn && abs(margin) <= 1e-8 { return true }
            return (outcome == .success) == (margin >= 0)
        }

        func fits(_ hold: VocalMatching.Hold, guided: Bool) -> Bool {
            guard (65...1000).contains(targetHz ?? 0), !replayed || guided,
                  changeCents == nil, turnCents == nil, consistency == nil,
                  (coverage > 0) == (meanAbsoluteCents != nil), (meanAbsoluteCents ?? 0) >= 0,
                  let longestMs, longestMs >= 0,
                  longestMs <= coverage * VocalResponseTrace.responseMs + 1e-8 else { return false }
            if coverage < VocalResponseTrace.minCoverage { return outcome == .unmeasurable }
            if longestMs >= Double(hold.rawValue) { return outcome == .success && finalCents != nil }
            return outcome == .failure
        }
    }
    let id: UUID
    let date: Date
    let mode: Mode
    let motion: String?
    let tolerance: Int?
    let holdMs: Int?
    let trials: [Trial]
    private(set) var setupEvidence: VocalSetupEvidence?
    private(set) var traceEvidence: VocalTraceEvidence?
    private(set) var localConditions: VocalConditions?
    private(set) var retainedIndicators: VocalIndicators?

    var indicators: VocalIndicators? {
        if let retainedIndicators { return retainedIndicators }
        guard let results = traceEvidence?.verifiedResults(for: self) else { return nil }
        return VocalIndicators(results)
    }

    @MainActor func includingIndicators(from session: VocalPractice) -> Self? {
        guard let plain = VocalSummary(session), self == plain || self == plain.includingSetup(from: session),
              let results = session.completed else { return nil }
        let evidence = VocalIndicators(results)
        guard evidence.fits(self) else { return nil }
        var saved = self
        saved.retainedIndicators = evidence
        return saved
    }

    func includingConditions(_ conditions: VocalConditions) -> Self? {
        guard localConditions == nil, conditions.valid else { return nil }
        var copy = self
        copy.localConditions = conditions
        return copy
    }

    var withoutPrivateDetails: Self {
        var copy = withoutTraces
        copy.localConditions = nil
        copy.retainedIndicators = nil
        return copy
    }

    /// Bind both independent choices to this confirmed round. Keep optional
    /// traces out of the default summary initializer and report projections.
    @MainActor func includingTraces(from session: VocalPractice) -> Self? {
        guard let plain = VocalSummary(session),
              self == plain || self == plain.includingSetup(from: session),
              let windows = session.takeConfirmedTraces() else { return nil }
        var saved = self
        saved.traceEvidence = VocalTraceEvidence(windows)
        return saved.valid ? saved : nil
    }

    var withoutTraces: Self {
        var copy = self
        copy.traceEvidence = nil
        return copy
    }

    @MainActor
    func includingSetup(from session: VocalPractice) -> Self? {
        guard VocalSummary(session) == self, let settings = VocalSetupEvidence(completed: session),
              settings.fits(self) else { return nil }
        var saved = self
        saved.setupEvidence = settings
        return saved
    }

    @MainActor init?(_ session: VocalPractice) {
        guard let result = session.completed, let finished = session.completedAt else { return nil }
        id = session.id
        date = finished
        switch session.exercise {
        case let .control(value):
            mode = .control
            motion = value.rawValue
            tolerance = nil
            holdMs = nil
        case let .matching(_, band, hold, policy):
            mode = switch policy {
            case .guided: .guided
            case .delayed: .delayed
            case .unassisted: .unassisted
            }
            motion = nil
            tolerance = band.rawValue
            holdMs = hold.rawValue
        }
        trials = result.map(Self.project)
    }

    static func project(_ item: VocalRound.Result) -> Trial {
        switch item {
        case let .control(score):
            return Trial(outcome: Outcome(rawValue: score.outcome.rawValue) ?? .unmeasurable,
                         coverage: score.coverage, changeCents: score.changeCents, turnCents: score.turnCents,
                         consistency: score.consistency, sdCents: score.sdCents)
        case let .matching(hz, replayed, score):
            return Trial(outcome: Outcome(rawValue: score.outcome.rawValue) ?? .unmeasurable,
                         coverage: score.coverage, targetHz: hz, replayed: replayed, sdCents: score.sdCents,
                         finalCents: score.finalCents, meanAbsoluteCents: score.maeCents, longestMs: score.longestMs)
        }
    }

    var valid: Bool {
        guard (0..<253_402_300_800).contains(date.timeIntervalSince1970),
              trials.count == (mode == .unassisted ? 3 : 1),
              setupEvidence?.fits(self) != false, traceEvidence?.fits(self) != false,
              localConditions?.valid != false, retainedIndicators?.fits(self) != false,
              retainedIndicators == nil || traceEvidence == nil,
              trials.allSatisfy(\.plausible) else { return false }
        if mode == .control {
            guard let motion = motion.flatMap(VocalControl.Motion.init(rawValue:)) else { return false }
            return tolerance == nil && holdMs == nil && trials.allSatisfy { $0.fits(motion) }
        }
        guard motion == nil, tolerance.flatMap(VocalMatching.Tolerance.init(rawValue:)) != nil,
              let hold = holdMs.flatMap(VocalMatching.Hold.init(rawValue:)) else { return false }
        return trials.allSatisfy { $0.fits(hold, guided: mode == .guided) }
    }
}

@MainActor @Observable
final class VocalHistory {
    private(set) var summaries: [VocalSummary] = []
    private(set) var failed = false
    // Preserve the last snapshot for integrity checks, never as current history after failure.
    var visibleSummaries: [VocalSummary] { failed ? [] : summaries }
    private(set) var revision = UUID()
    @ObservationIgnored private var source: Data?

    // A picker in any window holds the lease. Dismissing it or closing the
    // window releases it without leaving a persistent lock behind.
    final class ExportLease { fileprivate init() {} }
    @ObservationIgnored private weak var exportLease: ExportLease?

    var attempts: VocalAttempts { VocalAttempts(root: folder) }
    private let folder: URL
    private var file: URL { folder.appending(path: "vocal-summaries-v1.json") }
    private let limit = 50

    // The extra allowance is specific to the encoded, bounded trace fields.
    // Do not accept a large summary-only file or pad a tiny trace to the hard cap.
    private func fitsBudget(_ data: Data, _ rows: [VocalSummary]) throws -> Bool {
        guard data.count <= 1_310_720 else { return false }
        if data.count <= 262_144 { return true }
        var budget = 262_144
        for row in rows {
            if let traces = row.traceEvidence {
                budget += try JSONEncoder().encode(traces).count
            }
        }
        return data.count <= budget
    }

    private enum Failure: Error { case invalid }

    static func live() -> VocalHistory {
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["PITCHLAB_TEST_HISTORY"], let id = UUID(uuidString: value) {
            return VocalHistory(folder: URL.temporaryDirectory.appending(path: id.uuidString + "-voice"))
        }
        #endif
        return VocalHistory(folder: URL.applicationSupportDirectory.appending(path: "PitchLabVocal"))
    }

    init(folder: URL) {
        self.folder = folder
        do {
            guard let data = try readSource() else { return }
            let saved = try JSONDecoder().decode([VocalSummary].self, from: data)
            guard saved.count <= limit, Set(saved.map(\.id)).count == saved.count,
                  saved.allSatisfy(\.valid), try fitsBudget(data, saved) else { throw Failure.invalid }
            summaries = saved
            source = data
        } catch { failed = true }
    }

    private func readSource() throws -> Data? {
        do {
            let directory = try folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard directory.isDirectory == true, directory.isSymbolicLink == false else { throw Failure.invalid }
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false else { throw Failure.invalid }
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            // Only absence during lookup is a new history. A later read
            // failure or an unexpected path must block writes.
            return nil
        }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let length = try handle.seekToEnd()
        guard length > 0, length <= 1_310_720 else { throw Failure.invalid }
        try handle.seek(toOffset: 0)
        guard let data = try handle.read(upToCount: Int(length) + 1),
              data.count == Int(length) else { throw Failure.invalid }
        return data
    }

    /// Compare the complete bounded source, including rows outside the filter.
    func verifiedRows() throws -> [VocalSummary] {
        guard !failed else { throw Failure.invalid }
        do {
            guard try readSource() == source else { throw Failure.invalid }
            return summaries
        } catch {
            // Stop exposing cached rows after a replacement, deletion or read failure.
            failed = true
            throw error
        }
    }

    // A future client may add protocol fields this decoder ignores.
    // Neither comparisons nor writes may silently discard those differences.
    func requireKnownFields() throws {
        if let source {
            let encoded = try JSONEncoder().encode(summaries)
            guard let original = try JSONSerialization.jsonObject(with: source) as? NSArray,
                  let known = try JSONSerialization.jsonObject(with: encoded) as? NSArray,
                  original.isEqual(known) else { throw Failure.invalid }
        }
    }

    func beginExport(reviewedAt version: UUID, rows: [VocalSummary]) throws -> ExportLease {
        guard exportLease == nil, version == revision, !rows.isEmpty else { throw Failure.invalid }
        let current = try verifiedRows()
        guard rows.allSatisfy(current.contains) else { throw Failure.invalid }
        return try beginFilesExport(reviewedAt: version)
    }

    // Restored copies never become device summaries. Pin the shared writer
    // for either source until Files dismisses the reviewed document.
    func beginFilesExport(reviewedAt version: UUID) throws -> ExportLease {
        guard !failed, exportLease == nil, version == revision else { throw VocalFileIssue.stale }
        let lease = ExportLease()
        exportLease = lease
        return lease
    }

    @discardableResult
    func save(_ item: VocalSummary) -> Bool {
        guard !failed, item.valid else { return false }
        if let existing = summaries.first(where: { $0.id == item.id }) { return existing == item }
        return write(Array(([item] + summaries).prefix(limit)))
    }

    func delete(_ target: VocalSummary, reviewedAt version: UUID) -> Bool {
        guard version == revision, let index = summaries.firstIndex(of: target) else { return false }
        var remaining = summaries
        remaining.remove(at: index)
        return write(remaining)
    }

    @discardableResult
    private func write(_ items: [VocalSummary]) -> Bool {
        // Saving the 51st result also deletes a row. Block every mutation while
        // Files owns a snapshot, without turning temporary contention into an I/O failure.
        guard !failed, exportLease == nil else { return false }
        do {
            _ = try verifiedRows()
            try requireKnownFields()
            var directory = folder
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var properties = URLResourceValues()
            properties.isExcludedFromBackup = true
            try directory.setResourceValues(properties)
            let data = try JSONEncoder().encode(items)
            guard try fitsBudget(data, items) else { return false }
            // All app writes are serialized on the main actor. Do not suspend
            // between checking the last committed source and replacing it.
            _ = try verifiedRows()
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            source = data
            summaries = items
            revision = UUID()
            return true
        } catch {
            failed = true
            return false
        }
    }
}

extension VocalHistory {
    func includeVocal(_ mode: VocalSummary.Mode, in plan: inout ClearScope) throws {
        guard exportLease == nil else { throw ClearIssue.busy }
        guard !failed else { throw ManualError.invalid }
        let snapshot: ClearFile
        do {
            let names = try ClearFile.names(in: folder)
            guard !names.contains(where: { $0.hasPrefix(".clear-") }) else { throw ClearIssue.recovery }
            guard let source else {
                guard !names.contains(file.lastPathComponent) else { throw ClearIssue.changed }
                throw ClearIssue.empty
            }
            snapshot = try ClearFile(file, maximum: 1_310_720)
            guard try snapshot.verified() == source else { throw ClearIssue.changed }
            try ClearScope.verifyFields(summaries, source)
        } catch ClearIssue.empty {
            throw ClearIssue.empty
        } catch {
            failed = true
            throw error
        }
        plan.files = [snapshot]
        for row in summaries where row.mode == mode {
            plan.ids.insert(row.id)
            plan.removedScores += 1
            plan.trials += row.trials.count
            if row.traceEvidence != nil { plan.traces += 1 }
            if row.retainedIndicators != nil { plan.indicators += 1 }
            if row.localConditions != nil || row.setupEvidence != nil { plan.conditions += 1 }
        }
    }

    func clearVocal(_ plan: ClearScope, validate: () throws -> Void) throws {
        guard exportLease == nil, plan.vocalRevision == revision, let snapshot = plan.files.first,
              snapshot.url == file else { throw ClearIssue.changed }
        let retained = summaries.filter { !plan.ids.contains($0.id) }
        let bytes = try JSONEncoder().encode(retained)
        guard try fitsBudget(bytes, retained), try JSONDecoder().decode([VocalSummary].self, from: bytes) == retained
        else { throw ManualError.invalid }
        do {
            try snapshot.replace(with: bytes, validate: validate)
            source = bytes
            summaries = retained
            revision = UUID()
        } catch {
            if error as? ManualError == .uncertain || (try? verifiedRows()) == nil { failed = true }
            throw error
        }
    }
}

extension VocalHistory {
    /// Verify the opaque original before projecting existing result columns.
    /// Never evaluate trace windows or derive new metrics during transfer.
    func backupSource() throws -> [VocalSummary] {
        guard !failed, exportLease == nil else { throw VocalFileIssue.stale }
        do {
            let current: Data?
            do { current = try DirectionFileInput.verifiedBytes(file, maximum: 1_310_720) }
            catch ManualError.missing { current = nil }
            guard current == source else { throw VocalFileIssue.stale }
        } catch {
            if !(error is CancellationError) { failed = true }
            throw error
        }
        if let source { try ClearScope.verifyFields(summaries, source) }
        return summaries
    }
}
