import Foundation
import PitchLabCore

/// Display-time selection. The persisted summary remains unchanged.
struct HistorySelection: Equatable {
    enum Source: Hashable {
        case native, webExchange, appleExchange
    }

    var source: Source?
    var mode: DirectionMode?
    var level: Int?
    var from: Date?
    var through: Date?

    var isActive: Bool { source != nil || mode != nil || level != nil || from != nil || through != nil }

    func includes(_ candidate: Source) -> Bool { source == nil || source == candidate }

    func isInvalid(in calendar: Calendar) -> Bool {
        guard let from, let through else { return false }
        return calendar.compare(from, to: through, toGranularity: .day) == .orderedDescending
    }

    func matches(
        source: Source = .native, mode: DirectionMode, level: Int, date: Date, in calendar: Calendar
    ) -> Bool {
        guard !isInvalid(in: calendar), includes(source),
              self.mode.map({ $0 == mode }) ?? true,
              self.level.map({ $0 == level }) ?? true else { return false }
        return includesDay(date, in: calendar)
    }

    func includesDay(_ date: Date, in calendar: Calendar) -> Bool {
        if let from, calendar.compare(date, to: from, toGranularity: .day) == .orderedAscending {
            return false
        }
        if let through, calendar.compare(date, to: through, toGranularity: .day) == .orderedDescending {
            return false
        }
        return true
    }
}

/// The restored Web reader only accepts completed sessions of the three v1 protocols.
struct RestoredFilters: Equatable {
    enum Exercise: String, CaseIterable {
        case direction = "pitch-direction", control = "vocal-control", matching = "vocal-matching"
    }

    var exercise: Exercise?
    var mode: DirectionMode?
    var feedback: String?
    var difficulty: String?
    var from, through: Date?
    var dates: HistorySelection { HistorySelection(from: from, through: through) }
    var active: Bool { self != Self() }

    func rows(_ archive: [WebSession], calendar: Calendar) -> [WebSession] {
        let range = dates
        guard !range.isInvalid(in: calendar) else { return [] }
        return archive.filter { row in
            let start: Date
            let kind: Exercise
            let assessment: Bool
            let policy: String
            let level: String?
            switch row {
            case .direction(let info):
                guard let date = info.webStart else { return false }
                start = date
                kind = .direction
                assessment = info.mode == .assessment
                policy = assessment ? "final" : "immediate"
                level = String(info.level)
            case .vocal(let info, _):
                start = info.startedAt
                kind = info.control ? .control : .matching
                assessment = info.assessment
                policy = info.feedback
                level = info.control ? info.motion : info.toleranceCents.map { String($0) }
            }
            if let exercise, exercise != kind { return false }
            if let mode, (mode == .assessment) != assessment { return false }
            if let feedback, feedback != policy { return false }
            if let difficulty, difficulty != level { return false }
            return range.includesDay(start, in: calendar)
        }
    }
}
