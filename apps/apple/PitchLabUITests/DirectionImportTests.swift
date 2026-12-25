#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DirectionImportTests: XCTestCase {
    func testCancelSelectionDoesNotStageOrImport() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en"]
        app.launch()
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        tap("direction-file-import")
        let choose = app.buttons["direction-import-open"]
        XCTAssertTrue(choose.waitForExistence(timeout: 6))
        tap("direction-import-open")
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"] as NSArray)).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(choose.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertFalse(app.buttons["direction-import-confirm"].exists)
        XCTAssertFalse(app.staticTexts["direction-import-notice"].exists)
    }
}
#endif
