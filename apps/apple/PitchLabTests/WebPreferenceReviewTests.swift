import Foundation
import Testing
@testable import PitchLab

@MainActor
struct WebPreferenceReviewTests {
    private typealias Plan = WebPreferenceReview
    private let backup = WebFileInspection.Settings(theme: .dark, volume: 1, difficulty: 10,
                                                    solfege: false, target: 61)

    private func isolated(_ test: (UserDefaults) throws -> Void) throws {
        let name = "PitchLab-preferences-test-" + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("en", forKey: "language")
        defaults.set(230.5, forKey: "monitorAnchorHz")
        defaults.set("unchanged", forKey: "unrelatedConsent")
        try test(defaults)
        #expect(defaults.string(forKey: "language") == "en")
        #expect(defaults.double(forKey: "monitorAnchorHz") == 230.5)
        #expect(defaults.string(forKey: "unrelatedConsent") == "unchanged")
    }

    @Test func allFiveChangesAreExplicitAndUndoChecksItsSnapshot() throws {
        try isolated { defaults in
            var batches: [Set<String>] = []
            let store = Plan.Store(defaults: defaults) { entries in
                batches.append(Set(entries.keys))
                for (key, value) in entries { defaults.set(value, forKey: key) }
            }
            var plan = Plan(backup, in: defaults)
            #expect(plan.available == Plan.Field.allCases)
            #expect(plan.selected.isEmpty)
            #expect(plan.apply(in: store) == nil)
            #expect(batches.isEmpty)
            let before = plan.current
            plan.selected = Set(plan.available)
            let receipt = try #require(plan.apply(in: store))
            #expect(batches == [["appearance", "volume", DirectionSetup.preferenceKey, "solfege",
                                 DirectionPracticeGoal.preferenceKey]])
            let result = Plan(backup, in: defaults)
            #expect(result.available.isEmpty)
            #expect(result.current.theme == .dark && result.current.volume == 0.01)
            #expect(result.current.difficulty == 10 && !result.current.solfege && result.current.goal == 61)
            #expect(plan.apply(in: store) == nil)
            #expect(receipt.undo(in: store))
            #expect(Plan.Values(defaults) == before)
            #expect(!receipt.undo(in: store))
            #expect(batches.count == 2)
        }
    }

    @Test func staleSelectionAndUndoPreserveNewerEdits() throws {
        try isolated { defaults in
            let store = Plan.Store(defaults: defaults) { entries in
                for (key, value) in entries { defaults.set(value, forKey: key) }
            }
            var plan = Plan(backup, in: defaults)
            plan.selected = [.goal]
            defaults.set(0.87, forKey: "volume")
            #expect(plan.apply(in: store) == nil)
            #expect(Plan.Values(defaults).goal == 90)
            plan = Plan(backup, in: defaults)
            plan.selected = [.goal]
            let receipt = try #require(plan.apply(in: store))
            let after = Plan.Values(defaults)
            #expect(after.goal == 61 && after.volume == 0.87 && after.theme == .system)
            #expect(after.solfege && after.difficulty == 1200)
            defaults.set(72, forKey: DirectionPracticeGoal.preferenceKey)
            #expect(!receipt.undo(in: store))
            #expect(Plan.Values(defaults).goal == 72)
        }
    }

    @Test func invalidSelectionAndFailedPublicationDoNotApplyOtherChanges() throws {
        try isolated { defaults in
            let malformed = WebFileInspection.Settings(theme: .dark, volume: 0, difficulty: 13,
                                                        solfege: true, target: 110)
            var bad = Plan(malformed, in: defaults)
            bad.selected = [.volume, .theme]
            #expect(bad.available == [.theme])
            #expect(bad.apply(in: .init(defaults: defaults) { _ in Issue.record("Unexpected write") }) == nil)
            var plan = Plan(backup, in: defaults)
            plan.selected = [.volume, .theme]
            var writes = 0
            let partial = Plan.Store(defaults: defaults) { changes in
                writes += 1
                defaults.set(changes["volume"], forKey: "volume")
            }
            #expect(plan.apply(in: partial) == nil)
            #expect(writes == 2)
            #expect(Plan.Values(defaults) == plan.current)
        }
    }

    @Test func rollbackDoesNotOverwriteInterveningChanges() throws {
        try isolated { defaults in
            var plan = Plan(backup, in: defaults)
            plan.selected = [.theme, .volume, .goal]
            var writes = 0
            let store = Plan.Store(defaults: defaults) { entries in
                writes += 1
                if writes == 1 {
                    defaults.set(entries["volume"], forKey: "volume")
                    defaults.set(78, forKey: DirectionPracticeGoal.preferenceKey)
                } else {
                    #expect(Set(entries.keys) == ["volume"])
                    defaults.set(entries["volume"], forKey: "volume")
                }
            }
            #expect(plan.apply(in: store) == nil)
            let after = Plan.Values(defaults)
            #expect(writes == 2)
            #expect(after.theme == .system && after.goal == 78 && after.volume == 0.35)
        }
    }

    @Test func managedSelectionBlocksTheWholeApplyAndUndo() throws {
        try isolated { defaults in
            var plan = Plan(backup, in: defaults)
            plan.selected = [.theme, .volume]
            var forced = true
            var writes = 0
            let store = Plan.Store(defaults: defaults, isForced: { forced && $0 == "volume" }) { changes in
                writes += 1
                for (key, value) in changes { defaults.set(value, forKey: key) }
            }
            #expect(plan.apply(in: store) == nil)
            #expect(writes == 0 && Plan.Values(defaults) == plan.current)
            forced = false
            let receipt = try #require(plan.apply(in: store))
            let applied = Plan.Values(defaults)
            forced = true
            #expect(!receipt.undo(in: store))
            #expect(writes == 1 && Plan.Values(defaults) == applied)
        }
    }

    @Test func partialWriteSkipsNewlyManagedAndNewlyEditedKeysDuringRollback() throws {
        try isolated { defaults in
            var plan = Plan(backup, in: defaults)
            plan.selected = [.theme, .volume, .goal, .solfege]
            var batches = [Set<String>]()
            let store = Plan.Store(defaults: defaults, isForced: { key in
                guard !batches.isEmpty else { return false }
                // Simulate a later local edit between failed readback and compensation.
                if key == DirectionPracticeGoal.preferenceKey { defaults.set(81, forKey: key) }
                return key == "volume"
            }) { changes in
                batches.append(Set(changes.keys))
                for (key, value) in changes where key != "appearance" {
                    defaults.set(value, forKey: key)
                }
            }
            #expect(plan.apply(in: store) == nil)
            #expect(batches.count == 2 && batches.last == ["solfege"])
            let current = Plan.Values(defaults)
            #expect(current.theme == .system && current.volume == 0.01 && current.goal == 81 && current.solfege)
        }
    }

    @Test func zeroSessionBackupCanRestoreExactPercentages() throws {
        try isolated { defaults in
            let store = Plan.Store(defaults: defaults) { entries in
                for (key, value) in entries { defaults.set(value, forKey: key) }
            }
            for percent in [1, 2, 4, 5, 34, 61, 99, 100] {
                let json = #"{"schemaVersion":2,"syncVersion":2,"sessions":[],"settings":{"theme":"system","volume":\#(percent),"difficulty":1200,"solfege":true,"target":90}}"#
                let file = try WebFileInspection(bytes: Data(json.utf8))
                var plan = Plan(try #require(file.preferences), in: defaults)
                #expect(plan.available == [.volume])
                plan.selected = [.volume]
                _ = try #require(plan.apply(in: store))
                let level = Plan.Values(defaults).volume
                #expect(level == Double(percent) / 100)
                #expect(ReferenceTone(matchingHz: 440, volume: level) != nil)
                #expect(ReferenceTone.settingsA4(volume: level) != nil)
            }
        }
    }
}
