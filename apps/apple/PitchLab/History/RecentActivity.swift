import Foundation
import PitchLabCore

/// A bounded projection of already visible summaries. No history, trials or scores are cached.
struct RecentActivity {
    struct Score: Equatable {
        let successes: Int
        let measurable: Int
    }

    struct Item: Identifiable {
        enum ID: Hashable { case direction(UUID), vocal(UUID) }
        enum Kind: Equatable { case direction(DirectionMode, Int), vocal(VocalSummary.Mode) }

        let id: ID
        let completedAt: Date
        let kind: Kind
        let score: Score?
        let total: Int

        init(_ row: HistoryEntry) {
            id = .direction(row.id)
            completedAt = row.completedAt
            kind = .direction(row.mode, row.level)
            score = Score(successes: row.correct, measurable: row.total)
            total = row.total
        }

        init(_ row: VocalSummary) {
            id = .vocal(row.id)
            completedAt = row.date
            kind = .vocal(row.mode)
            let measurable = row.measurable
            score = measurable == 0 ? nil : Score(successes: row.successful, measurable: measurable)
            total = row.trials.count
        }

        // Break display ties deterministically without assigning temporal significance to a UUID.
        func precedes(_ other: Item) -> Bool {
            if completedAt != other.completedAt { return completedAt > other.completedAt }
            switch (id, other.id) {
            case let (.direction(a), .direction(b)), let (.vocal(a), .vocal(b)):
                return a.uuidString < b.uuidString
            case (.direction, .vocal): return true
            case (.vocal, .direction): return false
            }
        }
    }

    let savedCount: Int
    private(set) var recent: [Item] = []
    private(set) var latestAssessment: Item?
    private var assessmentDate: Date?

    init(direction: [HistoryEntry], vocals: [VocalSummary]) {
        savedCount = direction.count + vocals.count
        for row in direction { include(Item(row), assessment: row.mode == .assessment) }
        for row in vocals { include(Item(row), assessment: row.reportMode == .assessment) }
    }

    private mutating func include(_ item: Item, assessment: Bool) {
        if assessment {
            if let assessmentDate, item.completedAt == assessmentDate {
                latestAssessment = nil
            } else if assessmentDate.map({ item.completedAt > $0 }) ?? true {
                assessmentDate = item.completedAt
                latestAssessment = item
            }
        }
        if recent.count == 3, let oldest = recent.last {
            guard item.precedes(oldest) else { return }
            recent.removeLast()
        }
        let position = recent.firstIndex { item.precedes($0) } ?? recent.count
        recent.insert(item, at: position)
    }
}
