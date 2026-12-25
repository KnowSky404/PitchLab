import XCTest

/// Exercise full-screen iPad and iPhone destinations. An inline title can exist
/// in the accessibility tree even when the top tab capsule entirely covers it.
@MainActor
func assertRoundTitle(_ app: XCUIApplication, expected: String) {
    let heading = app.staticTexts["history-detail-heading"].firstMatch
    if UIDevice.current.userInterfaceIdiom == .pad {
        let tab = app.buttons["history"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        XCTAssertTrue(heading.waitForExistence(timeout: 5))
        XCTAssertEqual(heading.label, expected)
        XCTAssertTrue(heading.isHittable)
        XCTAssertGreaterThanOrEqual(heading.frame.minY, tab.frame.maxY)
        XCTAssertFalse(app.navigationBars[expected].exists)
    } else {
        XCTAssertTrue(app.navigationBars[expected].waitForExistence(timeout: 5))
        XCTAssertFalse(heading.exists)
    }
    XCTAssertTrue(app.navigationBars.firstMatch.buttons.firstMatch.isHittable)
}
