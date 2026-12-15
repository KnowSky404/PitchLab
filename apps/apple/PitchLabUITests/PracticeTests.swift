import XCTest

@MainActor
final class PracticeTests: XCTestCase {
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testPractice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launch()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func section(_ id: String, _ label: String) {
            let item = pad ? app.descendants(matching: .any)[id].firstMatch : app.tabBars.buttons[label]
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            item.tap()
        }

        XCTAssertTrue(app.buttons["daily"].waitForExistence(timeout: 10))
        let startedInEnglish = app.buttons["daily"].label.contains("Tone Explorer")
        if startedInEnglish {
            section("settings", "Settings")
            app.buttons["简体中文"].tap()
            XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
            section("home", "首页")
        }
        capture("Home")
        section("training", "训练")
        XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
        capture("Training")
        app.buttons["explorer"].tap()
        XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["selected-note"].label, "A4")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("440"))
        capture("Explorer")
        app.buttons["play"].tap()
        XCTAssertTrue(app.buttons["stop"].exists)
        app.buttons["stop"].tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 2))
        app.buttons["note-60"].tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C4")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("261"))
        app.segmentedControls.buttons.element(boundBy: 2).tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C5")
        XCTAssertTrue(app.buttons["play"].exists)
        app.buttons["note-81"].tap()
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("880"))
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["playback-error"].exists)
        app.buttons["play"].tap()
        section("history", "记录")
        XCTAssertTrue(app.staticTexts["还没有训练记录"].waitForExistence(timeout: 5))
        capture("HistoryEmpty")
        section("settings", "设置")
        XCTAssertTrue(app.buttons["English"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["local-history"].firstMatch.exists)
        capture("Settings")
        app.buttons["English"].tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture("English")
        if startedInEnglish { return }
        app.buttons["简体中文"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
    }
}
