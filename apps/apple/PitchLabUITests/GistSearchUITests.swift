import XCTest

@MainActor
final class GistSearchUITests: XCTestCase {
    func testChooseOnlyAfterExplicitLookupAndDiscardOnInactivity() {
        continueAfterFailure = false
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans"]
        app.launch()
        func tap(_ button: XCUIElement) {
            for _ in 0..<5 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 12))
        settings.tap()
        tap(app.buttons["manual-sync"])
        XCTAssertTrue(app.descendants(matching: .any)["simulated-provider"].firstMatch.waitForExistence(timeout: 8))
        let find = app.buttons["gist-search"]
        let first = app.buttons.matching(identifier: "gist-result").firstMatch
        XCTAssertFalse(first.exists)
        tap(find)
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertEqual(first.label, "abcde")
        XCTAssertEqual(app.buttons.matching(identifier: "gist-result").count, 2)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "GistChoices"
        image.lifetime = .keepAlways
        add(image)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(first.waitForNonExistence(timeout: 5))
        let token = app.secureTextFields["manual-secret"]
        for _ in 0..<4 where !token.isHittable { app.swipeDown() }
        let empty = token.value as? String
        tap(token)
        token.typeText("fixture\n")
        XCTAssertNotEqual(token.value as? String, empty)
        tap(find)
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        first.tap()
        let address = app.textFields["manual-address"]
        for _ in 0..<4 where !address.isHittable { app.swipeDown() }
        XCTAssertTrue(token.exists)
        XCTAssertEqual(token.value as? String, empty)
        XCTAssertEqual(address.value as? String, "abcde")
        XCTAssertFalse(app.buttons["manual-confirm"].exists)
        XCTAssertFalse(first.exists)
        XCTAssertTrue(app.staticTexts["gist-search-notice"].exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["gist-search-notice"].waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(address.value as? String, "abcde")
    }
}
