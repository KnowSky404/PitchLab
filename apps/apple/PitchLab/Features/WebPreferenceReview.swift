import Foundation
import PitchLabCore

/// An in-memory proposal for existing device preferences. Never accepts session records.
struct WebPreferenceReview: Equatable {
    enum Field: String, CaseIterable {
        case theme, volume, difficulty, solfege, goal
    }

    struct Values: Equatable {
        var theme: PitchAppearance
        var volume: Double
        var difficulty: Int
        var solfege: Bool
        var goal: Int

        init(_ defaults: UserDefaults) {
            theme = defaults.string(forKey: "appearance").flatMap(PitchAppearance.init(rawValue:)) ?? .system
            volume = defaults.object(forKey: "volume") as? Double ?? 0.35
            difficulty = DirectionSetup.practiceLevel(defaults.integer(forKey: DirectionSetup.preferenceKey))
            solfege = defaults.object(forKey: "solfege") as? Bool ?? true
            goal = DirectionPracticeGoal(defaults.integer(forKey: DirectionPracticeGoal.preferenceKey)).percent
        }

        private func differences(to next: Self) -> [String: Any] {
            var changes: [String: Any] = [:]
            if volume != next.volume { changes["volume"] = next.volume }
            if difficulty != next.difficulty { changes[DirectionSetup.preferenceKey] = next.difficulty }
            if solfege != next.solfege { changes["solfege"] = next.solfege }
            if goal != next.goal { changes[DirectionPracticeGoal.preferenceKey] = next.goal }
            if theme != next.theme { changes["appearance"] = next.theme.rawValue }
            return changes
        }

        // Publish one allow-listed set on the main actor, without replacing the defaults domain.
        @MainActor fileprivate func replace(with next: Self, in store: Store) -> Bool {
            guard self != next, Self(store.defaults) == self else { return false }
            let changes = differences(to: next)
            guard !changes.keys.contains(where: store.isForced) else { return false }
            store.publish(changes)
            let observed = Self(store.defaults)
            guard observed != next else { return true }

            // Refuse success on a partial readback. Never roll back an intervening edit.
            let mismatches = observed.differences(to: next)
            // A key may have become managed since preflight. Re-read its effective
            // value too, without reclaiming an edit already observed as different.
            let rollback = next.differences(to: self).filter { key, _ in
                mismatches[key] == nil && !store.isForced(key)
                    && Self(store.defaults).differences(to: next)[key] == nil
            }
            if !rollback.isEmpty { store.publish(rollback) }
            return false
        }
    }

    @MainActor struct Store {
        let defaults: UserDefaults
        let isForced: (String) -> Bool
        let publish: ([String: Any]) -> Void

        init(defaults: UserDefaults, isForced: ((String) -> Bool)? = nil,
             publish: @escaping ([String: Any]) -> Void) {
            self.defaults = defaults
            self.isForced = isForced ?? { defaults.objectIsForced(forKey: $0) }
            self.publish = publish
        }

        static let device = Store(defaults: .standard) { changes in
            // CFPreferences batches the write. Notify AppStorage observers after all keys are visible.
            let defaults = UserDefaults.standard
            let keys = changes.keys.sorted()
            for key in keys { defaults.willChangeValue(forKey: key) }
            CFPreferencesSetMultiple(changes as CFDictionary, nil, kCFPreferencesCurrentApplication,
                                     kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
            for key in keys.reversed() { defaults.didChangeValue(forKey: key) }
        }
    }

    struct Receipt {
        fileprivate let before: Values
        fileprivate let after: Values

        @MainActor func undo(in store: Store) -> Bool {
            after.replace(with: before, in: store)
        }
    }

    let id = UUID()
    let source: WebFileInspection.Settings
    let current: Values
    let available: [Field]
    var selected = Set<Field>()

    init(_ source: WebFileInspection.Settings, in defaults: UserDefaults) {
        self.source = source
        let values = Values(defaults)
        current = values
        available = Field.allCases.filter { field in
            switch field {
            case .theme: source.theme.rawValue != values.theme.rawValue
            case .volume:
                (1...100).contains(source.volume) && abs(Double(source.volume) / 100 - values.volume) > 1e-12
            case .difficulty: DirectionRound.levels.contains(source.difficulty) && source.difficulty != values.difficulty
            case .solfege: source.solfege != values.solfege
            case .goal: (60...100).contains(source.target) && source.target != values.goal
            }
        }
    }

    @MainActor func apply(in store: Store) -> Receipt? {
        guard !selected.isEmpty, selected.isSubset(of: available) else { return nil }
        var next = current
        for field in selected {
            switch field {
            case .theme:
                guard let theme = PitchAppearance(rawValue: source.theme.rawValue) else { return nil }
                next.theme = theme
            case .volume: next.volume = Double(source.volume) / 100
            case .difficulty: next.difficulty = source.difficulty
            case .solfege: next.solfege = source.solfege
            case .goal: next.goal = source.target
            }
        }
        guard current.replace(with: next, in: store) else { return nil }
        return Receipt(before: current, after: next)
    }
}
