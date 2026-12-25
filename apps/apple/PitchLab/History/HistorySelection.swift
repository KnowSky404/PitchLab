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
