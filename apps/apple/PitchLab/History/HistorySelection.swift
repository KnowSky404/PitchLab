import Foundation
import PitchLabCore

/// The Web readers check the complete canonical v1 protocol, not just the exercise.
/// Apple storage versions and playback profiles are not Web protocol IDs.
enum HistoryProtocol: String, CaseIterable {
    case direction = "pitch-direction"
    case control = "vocal-control"
    case matching = "vocal-matching"
    case noWebID

    init(_ session: WebSession) {
        switch session {
        case .direction(let row): self = row.isWeb ? .direction : .noWebID
        case .vocal(let info, _): self = info.control ? .control : .matching
        }
    }
}

/// Display-time selection. The persisted summary remains unchanged.
struct HistorySelection: Equatable {
    enum Source: Hashable {
        case native, webExchange, appleExchange
    }

    enum Exercise { case direction, control, matching }
    enum Status: String { case completed, incomplete, abandoned, invalid }
    enum Feedback { case immediate, final, guided, delayed, unassisted }
    enum Difficulty: Hashable { case cents(Int), motion(VocalControl.Motion) }

    var source: Source?
    var webProtocol: HistoryProtocol?
    var mode: DirectionMode?
    var exercise: Exercise?
    var status: Status?
    var feedback: Feedback?
    var difficulty: Difficulty?
    var from: Date?
    var through: Date?

    var isActive: Bool { self != Self() }

    func includes(_ candidate: Source) -> Bool { source == nil || source == candidate }

    func isInvalid(in calendar: Calendar) -> Bool {
        guard let from, let through else { return false }
        return calendar.compare(from, to: through, toGranularity: .day) == .orderedDescending
    }

    func matches(
        source: Source = .native, mode: DirectionMode, level: Int, date: Date, in calendar: Calendar
    ) -> Bool {
        matches(source, .direction, mode, .completed, mode == .practice ? .immediate : .final,
                .cents(level), date, calendar)
    }

    func matches(_ row: DirectionAttempt, in calendar: Calendar) -> Bool {
        guard let state = Status(rawValue: row.status.rawValue) else { return false }
        return matches(.native, .direction, row.mode, state, row.mode == .practice ? .immediate : .final,
                       .cents(row.level), Date(timeIntervalSince1970: Double(row.started)), calendar)
    }

    func matches(_ row: VocalSummary, in calendar: Calendar) -> Bool {
        let value = row.motion.flatMap(VocalControl.Motion.init(rawValue:)).map(Difficulty.motion)
            ?? row.tolerance.map(Difficulty.cents)
        return matchesVocal(row.mode, status: .completed, difficulty: value, date: row.date, in: calendar)
    }

    func matches(_ row: VocalAttempt, in calendar: Calendar) -> Bool {
        guard let state = Status(rawValue: row.status.rawValue),
              let kind = VocalSummary.Mode(rawValue: row.kind.rawValue) else { return false }
        // Checkpoints deliberately retain no motion or tolerance.
        return matchesVocal(kind, status: state, difficulty: nil,
                            date: Date(timeIntervalSince1970: Double(row.started)), in: calendar)
    }

    private func matchesVocal(_ kind: VocalSummary.Mode, status: Status, difficulty: Difficulty?,
                              date: Date, in calendar: Calendar) -> Bool {
        let policy: Feedback = switch kind {
        case .control, .guided: .guided
        case .delayed: .delayed
        case .unassisted: .unassisted
        }
        return matches(.native, kind == .control ? .control : .matching,
                       kind == .unassisted ? .assessment : .practice, status, policy, difficulty, date, calendar)
    }

    private func matches(_ origin: Source, _ module: Exercise, _ training: DirectionMode, _ state: Status,
                         _ policy: Feedback, _ value: Difficulty?, _ date: Date, _ calendar: Calendar) -> Bool {
        let recorded: HistoryProtocol = origin == .webExchange ? .direction : .noWebID
        return !isInvalid(in: calendar) && includes(origin) &&
            (webProtocol == nil || webProtocol == recorded) &&
            (mode == nil || mode == training) && (exercise == nil || exercise == module) &&
            (status == nil || status == state) && (feedback == nil || feedback == policy) &&
            (difficulty == nil || difficulty == value) && includesDay(date, in: calendar)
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
    typealias Exercise = HistorySelection.Exercise

    var exercise: Exercise?
    var webProtocol: HistoryProtocol?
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
            if let webProtocol, webProtocol != HistoryProtocol(row) { return false }
            if let exercise, exercise != kind { return false }
            if let mode, (mode == .assessment) != assessment { return false }
            if let feedback, feedback != policy { return false }
            if let difficulty, difficulty != level { return false }
            return range.includesDay(start, in: calendar)
        }
    }
}
