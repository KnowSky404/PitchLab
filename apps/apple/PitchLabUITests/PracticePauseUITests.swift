#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class PracticePauseUITests: XCTestCase {
    private let app = XCUIApplication()
    private let session = UUID().uuidString
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func enter() throws {
        continueAfterFailure = false
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans", "--pitchlab-silent-direction=" + session]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launch()
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 12) else {
            app.terminate()
            XCTFail("Missing explicit isolated silent session")
            return
        }
        tap("home-direction")
    }

    private func tap(_ id: String, back: Bool = false) {
        let button = app.buttons[id].firstMatch
        for _ in 0..<6 where !button.isHittable {
            if back { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(button.isHittable)
        button.tap()
    }

    private func respond() {
        let ready = app.staticTexts["awaiting-answer"]
        for _ in 0..<3 where !ready.waitForExistence(timeout: 3) { app.swipeDown() }
        XCTAssertTrue(ready.exists)
        tap("higher")
    }

    private func save() {
        tap("pause-practice")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 6))
        app.alerts.buttons[pad ? "Save and leave" : "保存并离开"].firstMatch.tap()
        XCTAssertTrue(app.buttons["pause-resume"].waitForExistence(timeout: 6))
    }

    func testPausedPracticeContinuesAfterRelaunchWithoutSavingScore() throws {
        try enter()
        tap("interval-700")
        tap("start-round")
        for index in 1...9 {
            respond()
            if index < 9 { tap("next-pair") }
        }
        save()
        app.terminate()
        try enter()
        XCTAssertFalse(app.staticTexts["playing-pair"].exists)
        let count = app.descendants(matching: .any)["pause-count"].firstMatch
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("9 / 10"))
        XCTAssertTrue(count.label.contains("700"))
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "SavedPlace"
        image.lifetime = .keepAlways
        add(image)
        tap("pause-resume")
        XCTAssertTrue(app.staticTexts["pause-unscored"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["trial-number"].label, "10 / 10")
        respond()
        XCTAssertTrue(app.staticTexts["pause-finished"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["practice-hum"].exists)
        XCTAssertFalse(app.staticTexts["practice-complete"].exists)
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        tap("reset-round")
        XCTAssertFalse(app.buttons["pause-resume"].exists)
        let history = pad ? app.buttons["history"] : app.tabBars.buttons["记录"]
        history.tap()
        XCTAssertTrue(app.staticTexts[pad ? "No sessions yet" : "还没有训练记录"].waitForExistence(timeout: 6))
    }

    func testDiscardRemovesOnlyPlaceAfterConfirmation() throws {
        try enter()
        tap("start-round")
        respond()
        save()
        tap("pause-discard", back: true)
        app.alerts.buttons[pad ? "Cancel" : "取消"].firstMatch.tap()
        XCTAssertTrue(app.buttons["pause-resume"].exists)
        tap("pause-discard", back: true)
        app.alerts.buttons[pad ? "Discard place" : "放弃进度"].firstMatch.tap()
        XCTAssertTrue(app.buttons["pause-resume"].waitForNonExistence(timeout: 5))
        app.terminate()
        try enter()
        XCTAssertFalse(app.buttons["pause-resume"].exists)
    }
}
#endif
