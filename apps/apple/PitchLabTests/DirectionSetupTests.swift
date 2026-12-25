import PitchLabCore
import Testing
@testable import PitchLab

struct DirectionSetupTests {
    @Test func defaultsAreValidatedAgainstTheProtocol() {
        let setup = DirectionSetup()
        #expect(setup.mode == .practice)
        #expect(DirectionSetup.fallback == 1200)
        for level in DirectionRound.levels {
            #expect(setup.level(preference: level) == level)
        }
        for invalid in [Int.min, -10, 0, 15, 1199, Int.max] {
            #expect(setup.level(preference: invalid) == 1200)
        }
    }

    @Test func onlyModeChangesDiscardExplicitChoices() {
        var setup = DirectionSetup()
        setup.selection = 25
        setup.mode = .practice
        #expect(setup.level(preference: 700) == 25)
        #expect(setup.level(preference: 100) == 25)
        setup.mode = .assessment
        for level in DirectionRound.levels {
            #expect(setup.level(preference: level) == 1200)
        }
        setup.selection = 400
        #expect(setup.level(preference: 100) == 400)
        setup.mode = .practice
        #expect(setup.level(preference: 100) == 100)
        #expect(setup.level(preference: 700) == 700)
    }

    @Test func aPreparedRoundKeepsItsOwnConditions() throws {
        var setup = DirectionSetup()
        let round = try DirectionRound(mode: setup.mode, level: setup.level(preference: 700)) { 0.3 }
        setup.mode = .assessment
        #expect(setup.level(preference: 25) == 1200)
        #expect(round.mode == .practice)
        #expect(round.level == 700)
        #expect(round.trialCount == 10)
        #expect(round.phase == .ready)
        #expect(round.result == nil)
    }
}
