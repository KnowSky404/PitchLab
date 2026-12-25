#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class PracticeGoalTests: XCTestCase {
    func testSilentGoalEnglish() { checkGoal(english: true) }
    func testSilentGoalChinese() { checkGoal(english: false) }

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
