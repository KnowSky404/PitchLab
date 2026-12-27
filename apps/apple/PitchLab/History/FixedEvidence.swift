import Foundation
import PitchLabCore

/// Only the dimensions that can vary within each verified, fixed v1 profile.
/// No trial, identifier, date or unverified condition leaves the reader.
struct FixedEvidence {
    /// JS toFixed(1) rounds a halfway value toward the larger magnitude.
    /// Only .25 and .75 are exact binary ties at one decimal place.
    static func percentage(_ value: Double) -> String {
        let percent = value * 100
        let tie = percent.truncatingRemainder(dividingBy: 0.5) == 0.25
        return String(format: "%.1f%%", tie ? percent.nextUp : percent)
    }

    enum Source: Hashable { case device, webDirection, webSessions }
    struct Condition: Hashable {
        let source: Source
        let level: Int
        let minHz, maxHz, volume, gain: Double

        // Preserve the raw multiplier for Apple grouping. Web stores integral percentages.
        var volumePercent: Double { source == .device ? volume * 100 : volume }
    }

    struct Group: Identifiable {
        let id: Condition
        let sessions, correct, answered: Int
        let estimate: WilsonEstimate
    }

    private var counts: [Condition: (sessions: Int, correct: Int, answered: Int)] = [:]
    private var order: [Condition] = []
    private(set) var excluded = 0

    var groups: [Group] {
        order.compactMap { key in
            guard let row = counts[key], let estimate = WilsonEstimate(correct: row.correct, count: row.answered)
            else { return nil }
            return Group(id: key, sessions: row.sessions, correct: row.correct, answered: row.answered, estimate: estimate)
        }
    }

    private mutating func add(_ key: Condition, correct: Int, answered: Int) {
        if counts[key] == nil { order.append(key) }
        var row = counts[key] ?? (0, 0, 0)
        row.sessions += 1
        row.correct += correct
        row.answered += answered
        counts[key] = row
    }

    mutating func includeWeb(_ rows: [WebSession], archive: WebRestoreArchive) throws {
        for case .direction(let row) in rows where row.mode == .assessment {
            guard row.isWeb else { throw ManualError.invalid }
            let web = try WebDirection(row.source)
            let c = web.detailConditions
            guard web.mode == .assessment, !c.allowsReplay, web.detailTrials.count == 20,
                  web.correct == row.correct, web.level == row.level else { throw ManualError.invalid }
            let key = Condition(source: archive == .direction ? .webDirection : .webSessions,
                                level: web.level, minHz: c.minHz, maxHz: c.maxHz,
                                volume: Double(c.volumePercent), gain: c.gain)
            add(key, correct: web.correct, answered: web.detailTrials.count)
        }
    }

    /// Enumerate only the bounded assessment receipt folder, never the device score archive.
    static func device(_ rows: [HistoryEntry], scores: HistoryFolder, answers: PracticeDetailFolder,
                       imported: Set<UUID>) throws -> Self {
        let names = try ClearFile.names(in: answers.url)
        guard names.count <= PracticeDetailFolder.limit, Set(rows.map(\.id)).count == rows.count
        else { throw ManualError.conflict }
        let selected = Dictionary(uniqueKeysWithValues: rows.filter { $0.mode == .assessment }.map { ($0.id, $0) })
        var report = Self()
        report.excluded = selected.count
        var checked: [ClearFile] = []
        for name in names {
            guard let id = UUID(uuidString: String(name.dropLast(5))),
                  answers.file(id).lastPathComponent == name else { throw ManualError.invalid }
            guard let row = selected[id] else { continue }
            guard !imported.contains(id) else { throw ManualError.conflict }
            let score = try ClearFile(scores.file(id), maximum: 1024)
            let detail = try ClearFile(answers.file(id), maximum: 16_384)
            guard try ManualBackup.decodeScore(score.verified()) == row,
                  let receipt = try answers.portableAnswer(for: row),
                  try receipt.encoded() == detail.verified() else { throw ManualError.conflict }
            checked += [score, detail]
            // The v2 reader already checks generator, trial balance, replay, score and gain.
            guard receipt.profile == PracticeDetailFolder.Receipt.profile(.assessment, simulated: false),
                  receipt.trials.count == 20 else { continue }
            report.add(Condition(source: .device, level: row.level, minHz: 110, maxHz: 880,
                                 volume: receipt.volume, gain: receipt.gain),
                       correct: row.correct, answered: receipt.trials.count)
            report.excluded -= 1
        }
        guard try ClearFile.names(in: answers.url) == names else { throw ManualError.conflict }
        for file in checked { _ = try file.verified() }
        return report
    }
}
