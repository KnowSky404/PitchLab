import PitchLabCore

/// One setup screen. Explicit choices stay here and never change the saved preference.
struct DirectionSetup {
    static let fallback = 1200
    static let preferenceKey = scopedKey("directionPracticeCents")

    static func scopedKey(_ key: String) -> String {
        #if DEBUG && targetEnvironment(simulator)
        // A silent UI test can relaunch with its own preference without changing the app default.
        if let session = SilentDirectionPlayback.session { return key + "." + session }
        #endif
        return key
    }

    var mode = DirectionMode.practice {
        didSet { if mode != oldValue { selection = nil } }
    }
    var selection: Int?

    static func practiceLevel(_ stored: Int) -> Int {
        DirectionRound.levels.contains(stored) ? stored : fallback
    }

    func level(preference: Int) -> Int {
        if let selection, DirectionRound.levels.contains(selection) { return selection }
        return mode == .practice ? Self.practiceLevel(preference) : Self.fallback
    }
}
