#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class PracticeGoalTests: XCTestCase {
    func testSilentGoalEnglish() { checkGoal(english: true) }
    func testSilentGoalChinese() { checkGoal(english: false) }

    func testSuggestedPracticeEnglish() { checkAdvice(english: true, percent: 89, expected: 100) }
    func testSuggestedPracticeChinese() { checkAdvice(english: false, percent: 100, expected: 200) }

    private func checkAdvice(english: Bool, percent: Int, expected: Int) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", english ? "en" : "zh-Hans", "-appearance", "system",
                               "-directionPracticeGoalPercent." + session, String(percent),
                               "-directionPracticeCents." + session, "25",
                               "--pitchlab-silent-direction=" + session, "--pitchlab-advice-example=" + session]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 12))
        XCTAssertTrue(app.staticTexts["goal-example"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["practice-goal-title"].label.contains("\(percent)%"))
        let conditions = app.staticTexts["advice-conditions"].label
        for value in ["200", "35%", "110–880 Hz"] { XCTAssertTrue(conditions.contains(value)) }
        XCTAssertTrue(app.staticTexts["practice-goal-previous"].label.contains("10"))
        XCTAssertTrue(app.staticTexts["advice-previous-verdict"].label.contains(english ? "met" : "达到"))
        let reason = app.staticTexts["practice-goal-suggestion"]
        XCTAssertTrue(reason.label.contains(english ? "smaller" : "未达标"))
        func tap(_ item: XCUIElement) {
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            for _ in 0..<10 where !item.isHittable {
                if item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(item.isHittable)
            // The large Home header can still be settling after a swipe.
            // Require a stable hit target before sending a single tap.
            var frame = item.frame
            var settled = false
            for _ in 0..<15 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                let current = item.frame
                if current == frame && item.isHittable {
                    settled = true
                    break
                }
                frame = current
            }
            XCTAssertTrue(settled)
            item.tap()
        }
        let action = app.buttons["advice-try"]
        XCTAssertTrue(action.label.contains("\(expected)"))
        for _ in 0..<8 where !action.isHittable { app.swipeUp(velocity: .slow) }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "PracticeAdvice-\(percent)"
        shot.lifetime = .keepAlways
        add(shot)
        tap(action)
        func checkSetup(_ level: Int) {
            XCTAssertTrue(app.buttons["start-round"].waitForExistence(timeout: 5))
            // Accessibility sizes use a single-column lazy grid. Materialize
            // the lower presets without tapping or altering the selection.
            let preset = app.buttons["interval-\(level)"]
            for _ in 0..<5 where !preset.exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(preset.exists)
            XCTAssertTrue(preset.isSelected)
            XCTAssertFalse(app.staticTexts["awaiting-answer"].exists)
            XCTAssertFalse(app.staticTexts["playing-pair"].exists)
        }
        checkSetup(expected)
        tap(app.segmentedControls.buttons.element(boundBy: 1))
        checkSetup(1200)
        tap(app.segmentedControls.buttons.element(boundBy: 0))
        checkSetup(25)
        app.navigationBars.buttons.firstMatch.tap()
        // A sliver underneath the translucent navigation bar can report
        // hittable. Reveal the full Home link before making the one tap.
        let home = app.buttons["home-direction"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        let bar = app.navigationBars.firstMatch
        for _ in 0..<8 {
            if home.frame.minY > bar.frame.maxY && home.isHittable { break }
            app.swipeDown(velocity: .slow)
        }
        XCTAssertGreaterThan(home.frame.minY, bar.frame.maxY)
        XCTAssertLessThan(home.frame.maxY, app.frame.maxY)
        tap(home)
        checkSetup(25)
    }

    private func checkGoal(english: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", english ? "en" : "zh-Hans", "--pitchlab-silent-direction=" + session]
        defer { app.terminate() }

        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name + (english ? "-en" : "-zh-Hans")
            image.lifetime = .keepAlways
            add(image)
        }

        func openHome() -> Bool {
            app.launch()
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                XCTFail("Expected an isolated silent session.")
                return false
            }
            return true
        }

        func checkEmptyGoal(_ percent: Int, minimum: Int) {
            let title = app.staticTexts["practice-goal-title"]
            let aim = app.staticTexts["practice-goal-aim"]
            for _ in 0..<5 where !aim.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(aim.isHittable)
            let prefix = english ? "Pitch Direction goal · " : "音高辨别目标 · "
            XCTAssertEqual(title.label, prefix + "\(percent)%")
            XCTAssertEqual(aim.label, english
                ? "Aim for at least \(minimum) correct out of 10."
                : "每轮 10 题，目标是至少答对 \(minimum) 题。")
            XCTAssertFalse(app.staticTexts["practice-goal-verdict"].exists)
            XCTAssertFalse(app.staticTexts["practice-goal-previous"].exists)
            XCTAssertFalse(app.staticTexts["practice-goal-suggestion"].exists)
            XCTAssertFalse(app.buttons["advice-try"].exists)
            XCTAssertFalse(app.staticTexts["goal-example"].exists)
            XCTAssertFalse(app.staticTexts["practice-goal-score"].exists)
        }

        guard openHome() else { return }
        checkEmptyGoal(90, minimum: 9)
        capture("GoalEmpty")
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons[english ? "Settings" : "设置"]
        settings.tap()
        let picker = app.buttons["practice-goal-picker"]
        for _ in 0..<5 where !picker.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(picker.isHittable)
        XCTAssertTrue(picker.label.contains(english ? "Practice goal" : "练习目标"))
        XCTAssertTrue(picker.label.contains("90%"))
        picker.tap()
        let choice = app.buttons["80%"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
        XCTAssertTrue(picker.label.contains("80%"))
        capture("GoalSetting")
        let sync = app.buttons["manual-sync"]
        for _ in 0..<5 where !sync.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(sync.isHittable)
        let home = pad ? app.buttons["home"] : app.tabBars.buttons[english ? "Home" : "首页"]
        home.tap()
        checkEmptyGoal(80, minimum: 8)
        app.terminate()
        guard openHome() else { return }
        checkEmptyGoal(80, minimum: 8)
    }
}
#endif
