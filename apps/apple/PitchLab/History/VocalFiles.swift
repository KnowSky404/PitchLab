import CryptoKit
import Foundation
import PitchLabCore

/// A closed projection of the original completed result. No option to attach
/// notes, setup, traces or indicators. Never reconstruct a live VocalSummary.
struct VocalFileRow: Codable, Equatable, Identifiable {
    let id: UUID
    let date: Date
    let mode: VocalSummary.Mode
    let motion: String?
    let tolerance: Int?
    let holdMs: Int?
    let trials: [VocalSummary.Trial]

    init(_ row: VocalSummary) throws {
        guard row.traceEvidence == nil else { throw VocalFileIssue.traced }
        id = row.id
        date = row.date
        mode = row.mode
        motion = row.motion
        tolerance = row.tolerance
        holdMs = row.holdMs
        trials = row.trials
        guard valid else { throw ManualError.invalid }
    }

    // Only enforce invariants recoverable from the result. Missing observed
    // fields stay absent and an unmeasurable trial never becomes a miss.
    var valid: Bool {
        guard (0..<253_402_300_800).contains(date.timeIntervalSince1970),
              trials.count == (mode == .unassisted ? 3 : 1),
              trials.allSatisfy(\.plausible) else { return false }
        let span = 1200 * log2(PitchDetector.maxHz / PitchDetector.minHz)
        guard trials.allSatisfy({ ($0.sdCents ?? 0) <= span / 2 + 1e-8 }) else { return false }
        if mode == .control {
            guard let motion = motion.flatMap(VocalControl.Motion.init(rawValue:)),
                  tolerance == nil, holdMs == nil else { return false }
            let trial = trials[0]
            return trial.fits(motion) && controlFieldsCanCoexist(trial, motion: motion)
        }
        guard motion == nil, let hold = holdMs.flatMap(VocalMatching.Hold.init(rawValue:)),
              let tolerance, VocalMatching.Tolerance(rawValue: tolerance) != nil else { return false }
        return trials.allSatisfy { trial in
            guard trial.fits(hold, guided: mode == .guided),
                  let target = trial.targetHz, let duration = trial.longestMs else { return false }
            let low = 1200 * log2(PitchDetector.minHz / target) - 1e-8
            let high = 1200 * log2(PitchDetector.maxHz / target) + 1e-8
            if let final = trial.finalCents {
                guard trial.coverage * VocalResponseTrace.responseMs >= 240 - 1e-8,
                      (low...high).contains(final) else { return false }
            } else if duration >= 240 { return false }
            if let mae = trial.meanAbsoluteCents {
                let limit = max(abs(low), abs(high))
                let band = Double(tolerance) + 1e-8
                let valid = trial.coverage * VocalResponseTrace.responseMs
                // The longest in-band window contributes at most the band
                // to MAE. Allow the evaluator's 1e-6 ms gap at each joint.
                let inside = max(0, duration - 126e-6)
                let upper = (inside * band + (valid - inside) * limit) / valid
                guard mae <= upper + 1e-8, duration > 0 || mae >= band - 1e-8,
                      let sd = trial.sdCents, sd * sd <= mae * limit + 1e-8 else { return false }
                // Absolute error has no greater variance than signed error.
                // A final median has at least half of a 240 ms stable window
                // on the side away from MAE, less the allowed joint gaps.
                let varianceBudget = valid * sd * sd + 1e-6
                let excess = max(0, mae - band)
                guard inside * excess * excess <= varianceBudget else { return false }
                if let final = trial.finalCents {
                    let support = 120.0 - 126e-6
                    let delta = abs(final) - mae
                    guard support * abs(final) <= valid * mae + 1e-6,
                          support * delta * delta <= varianceBudget else { return false }
                }
                if duration == VocalResponseTrace.responseMs {
                    guard let final = trial.finalCents, abs(final) <= band,
                          mae <= band + 1e-8, sd <= band + 1e-8 else { return false }
                }
            }
            return true
        }
    }

    // Check whether *any* set of valid bins can explain the stored fields.
    // Do not assume a response shape, infer a pitch or re-score the trial.
    private func controlFieldsCanCoexist(_ trial: VocalSummary.Trial, motion: VocalControl.Motion) -> Bool {
        let valid = trial.coverage * VocalResponseTrace.responseMs
        let turn = motion == .arch || motion == .dip
        // Each median has at least 75 ms of support beyond it. For
        // disjoint bins separated by d, their weighted squared deviation
        // is at least 2 * 75 * (d / 2)^2. A pivot is between its medians.
        let sd = trial.sdCents ?? 0
        let change = trial.changeCents ?? 0
        let pivotDelta = trial.turnCents ?? 0
        var distance = max(abs(change), abs(pivotDelta))
        if turn, trial.turnCents != nil, trial.changeCents != nil {
            distance = max(distance, abs(pivotDelta - change))
        }
        if let consistency = trial.consistency, consistency < 1 {
            distance = max(distance, motion == .steady ? 35 : 10)
        }
        guard 37.5 * distance * distance <= valid * sd * sd + 1e-6 else { return false }
        // VocalControl uses ten 500 ms bins with at least 150 ms of voice.
        for bins in 0..<(1 << 10) {
            let count = Double(bins.nonzeroBitCount)
            guard valid >= count * 150 - 1e-8,
                  valid <= count * 500 + (10 - count) * 150 + 1e-8 else { continue }
            let start = bins & 0b11 != 0
            let endpoints = start && bins & (0b11 << 8) != 0
            let pivot = turn && start && bins & (0b11 << 4) != 0
            guard endpoints == (trial.changeCents != nil), pivot == (trial.turnCents != nil) else { continue }
            // Exclude the pair across the pivot for arch and dip.
            let adjacent = bins & (bins >> 1)
            let pairs = (turn ? adjacent & ~(1 << 4) : adjacent).nonzeroBitCount
            let measurable = endpoints && (!turn || pivot) && pairs >= 4
                && trial.coverage >= VocalResponseTrace.minCoverage
            guard measurable == (trial.outcome != .unmeasurable) else { continue }
            if pairs == 0 {
                if trial.consistency == nil { return true }
            } else if let consistency = trial.consistency,
                      (0...pairs).contains(where: { Double($0) / Double(pairs) == consistency }) {
                return true
            }
        }
        return false
    }
}

enum VocalFileIssue: Error { case traced, empty, capacity, consent, stale }

struct VocalFiles: Equatable {
    static let filename = "pitchlab-apple-vocal.json"
    static let limit = 262_144
    static let capacity = 50
    enum Source: String, Codable { case device, restored }

    private struct Payload: Codable {
        let format: String
        let version: Int
        let source: Source
        let rows: [VocalFileRow]
    }
    private struct Envelope: Codable {
        let payload: Payload
        let sha256: String
    }

    let source: Source
    let rows: [VocalFileRow]

    init(_ source: Source, _ rows: [VocalFileRow]) {
        self.source = source
        self.rows = rows.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    /// Detect accidental corruption. A checksum is not proof of provenance.
    private func envelope() throws -> Envelope {
        guard rows.count <= Self.capacity else { throw VocalFileIssue.capacity }
        guard Set(rows.map(\.id)).count == rows.count, rows.allSatisfy(\.valid) else { throw ManualError.invalid }
        let payload = Payload(format: "pitchlab-apple-vocal", version: 1, source: source, rows: rows)
        let digest = SHA256.hash(data: try FilesBackup.canonical(payload))
        return Envelope(payload: payload, sha256: digest.map { String(format: "%02x", $0) }.joined())
    }

    func checksum() throws -> String { try envelope().sha256 }

    func bytes() throws -> Data {
        let data = try FilesBackup.canonical(envelope())
        guard data.count <= Self.limit else { throw ManualError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= limit else { throw ManualError.tooLarge }
        let file = try JSONDecoder().decode(Envelope.self, from: data)
        let value = Self(file.payload.source, file.payload.rows)
        // Also rejects unsupported versions, unknown or duplicate keys, and
        // normalization of types, dates or order by Foundation.
        guard try value.bytes() == data else { throw ManualError.invalid }
        return value
    }
}

struct VocalArchive: Equatable {
    static let filename = "restored-vocal-v1.json"
    let snapshot: ClearFile?
    let records: VocalFiles

    init(root: URL) throws {
        let url = root.appending(path: "manual").appending(path: Self.filename)
        let file: ClearFile
        do { file = try ClearFile(url, maximum: VocalFiles.limit) }
        catch ManualError.missing {
            snapshot = nil
            records = VocalFiles(.restored, [])
            return
        }
        snapshot = file
        records = try VocalFiles.decode(file.verified())
        guard records.source == .restored else { throw ManualError.invalid }
    }

    func adding(_ incoming: VocalFiles, native: [VocalSummary]) throws -> VocalFiles {
        var merged = Dictionary(uniqueKeysWithValues: records.rows.map { ($0.id, $0) })
        for row in incoming.rows {
            if let saved = native.first(where: { $0.id == row.id }) {
                guard saved.traceEvidence == nil else { throw VocalFileIssue.traced }
                guard try VocalFileRow(saved) == row else { throw ManualError.conflict }
            } else if let existing = merged[row.id] {
                guard existing == row else { throw ManualError.conflict }
            } else { merged[row.id] = row }
        }
        let result = VocalFiles(.restored, Array(merged.values))
        _ = try result.bytes()
        return result
    }
}

enum VocalTransfer {
    case export(VocalFiles.Source)
    case restore(Data)
}

@MainActor final class VocalFileReview: Identifiable {
    let id = UUID()
    let file: VocalFiles
    let restoring: Bool
    let excluded: Int
    let additions: Int
    let checksum: String
    private let scope: UUID
    private let revision: UUID
    private let history: HistoryStore
    private let vocals: VocalHistory
    private let prior: VocalArchive
    private let next: VocalFiles
    private var live = true

    init(_ action: VocalTransfer, history: HistoryStore, vocals: VocalHistory) throws {
        guard let scope = history.vocalFileScope else { throw VocalFileIssue.stale }
        self.history = history
        self.vocals = vocals
        self.scope = scope
        revision = vocals.revision
        let saved = try history.checkedVocalArchive()
        prior = saved
        let native = try vocals.backupSource()
        switch action {
        case .export(let source):
            restoring = false
            if source == .device {
                let eligible = native.filter { $0.traceEvidence == nil }
                excluded = native.count - eligible.count
                file = VocalFiles(.device, try eligible.map(VocalFileRow.init))
            } else {
                excluded = 0
                file = saved.records
            }
            next = saved.records
        case .restore(let bytes):
            restoring = true
            excluded = 0
            let incoming = try VocalFiles.decode(bytes)
            file = incoming
            next = try saved.adding(incoming, native: native)
        }
        guard !file.rows.isEmpty else {
            if excluded > 0 { throw VocalFileIssue.traced }
            throw VocalFileIssue.empty
        }
        _ = try file.bytes()
        checksum = try file.checksum()
        additions = next.rows.count - saved.records.rows.count
        try verify()
    }

    func cancel() { live = false }

    private func verify() throws {
        guard scope == history.vocalFileScope, revision == vocals.revision,
              try history.checkedVocalArchive() == prior else { throw VocalFileIssue.stale }
        try history.checkVocalTransfer(next, including: file, vocals: vocals)
    }

    struct Export {
        let bytes: Data
        let lease: VocalHistory.ExportLease
    }

    func confirm(grant: UUID?) throws -> Export? {
        guard live else { throw VocalFileIssue.stale }
        live = false
        guard grant == id else { throw VocalFileIssue.consent }
        try Task.checkCancellation()
        try verify()
        if !restoring {
            return try Export(bytes: file.bytes(), lease: vocals.beginFilesExport(reviewedAt: revision))
        }
        if additions > 0 {
            try history.publishVocal(next, prior: prior, scope: scope, vocals: vocals,
                                     revision: revision, including: file)
        }
        return nil
    }
}
