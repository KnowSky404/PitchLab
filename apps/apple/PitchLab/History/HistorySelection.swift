import Foundation
import PitchLabCore

/// Display-time selection. The persisted summary remains unchanged.
struct HistorySelection: Equatable {
    var mode: DirectionMode?
    var level: Int?
    var from: Date?
    var through: Date?

    var isActive: Bool { mode != nil || level != nil || from != nil || through != nil }

    func isInvalid(in calendar: Calendar) -> Bool {
        guard let from, let through else { return false }
        return calendar.compare(from, to: through, toGranularity: .day) == .orderedDescending
    }

    func matches(mode: DirectionMode, level: Int, date: Date, in calendar: Calendar) -> Bool {
        guard !isInvalid(in: calendar),
              self.mode.map({ $0 == mode }) ?? true,
              self.level.map({ $0 == level }) ?? true else { return false }
        if let from, calendar.compare(date, to: from, toGranularity: .day) == .orderedAscending {
            return false
        }
        if let through, calendar.compare(date, to: through, toGranularity: .day) == .orderedDescending {
            return false
        }
        return true
    }
}
