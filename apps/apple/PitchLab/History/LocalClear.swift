import Foundation
import PitchLabCore

enum ClearCategory: Equatable {
    enum Source: String { case device, scores, files }
    case direction(Source, DirectionMode, detailsOnly: Bool)
    case vocal(VocalSummary.Mode)
    case restoredVocal(VocalSummary.Mode)
    case web(WebRestoreArchive, WebClearGroup)
}

enum ClearIssue: Error { case empty, busy, protected, changed, recovery }

struct ClearScope: Equatable {
    let category: ClearCategory
    let generation: UUID
    let vocalRevision: UUID
    var files: [ClearFile] = []
    var retainedScores: [ClearFile] = []
    var ids: Set<UUID> = []
    var webKeys: Set<String> = []
    var webRevision: UUID?
    var removedScores = 0
    var answerSets = 0
    var trials = 0
    var conditions = 0
    var traces = 0
    var indicators = 0
}

@MainActor final class ClearReview: Identifiable {
    let id = UUID()
    let scope: ClearScope
    private var active = true

    init(_ scope: ClearScope) { self.scope = scope }

    func cancel() { active = false }

    func confirm(history: HistoryStore, vocals: VocalHistory) throws {
        guard active else { throw ClearIssue.changed }
        active = false
        try history.commitClear(scope, vocals: vocals)
    }
}

extension PracticeDetailFolder {
    /// Include legacy details, but never infer an owner from a filename alone.
    func includeAnswers(for rows: [HistoryEntry], in plan: inout ClearScope) throws {
        let names = try ClearFile.names(in: url)
        guard names.count <= Self.limit else { throw ManualError.tooLarge }
        let byName = Dictionary(uniqueKeysWithValues: rows.map { (file($0.id).lastPathComponent, $0) })
        for name in names {
            guard let row = byName[name] else { throw ClearIssue.protected }
            let item = try ClearFile(file(row.id), maximum: 16_384)
            guard let detail = load(row) else { throw ManualError.invalid }
            let data = try item.verified()
            if !data.starts(with: "2\n".utf8) {
                try ClearScope.verifyFields(detail, data)
            }
            plan.files.append(item)
            plan.ids.insert(row.id)
            plan.answerSets += 1
            plan.trials += detail.trials.count
            if detail.conditions != nil || data.starts(with: "2\n".utf8) { plan.conditions += 1 }
        }
    }
}

extension ClearScope {
    /// Reject fields a legacy decoder ignores, including duplicate object keys.
    static func verifyFields<T: Encodable>(_ value: T, _ bytes: Data) throws {
        func fields(_ data: Data) -> Int {
            var quoted = false, escaped = false, count = 0
            for byte in data {
                if escaped { escaped = false }
                else if byte == 92 { escaped = true }
                else if byte == 34 { quoted.toggle() }
                else if !quoted && byte == 58 { count += 1 }
            }
            return count
        }
        let known = try JSONEncoder().encode(value)
        guard fields(bytes) == fields(known),
              let original = try JSONSerialization.jsonObject(with: bytes) as? NSObject,
              try original.isEqual(JSONSerialization.jsonObject(with: known)) else { throw ManualError.invalid }
    }
}
