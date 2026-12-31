#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DirectionTitleTests: XCTestCase {
    func testEnglishTitles() { verifyTitles(english: true) }
    func testChineseTitles() { verifyTitles(english: false) }

    private func verifyTitles(english: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchArguments = ["-language", english ? "en" : "zh-Hans", "--pitchlab-silent-direction=" + session]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launch()
        defer { app.terminate() }
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 12) else {
            XCTFail("Missing isolated silent session")
            return
        }
        let topTabs = UIDevice.current.userInterfaceIdiom == .pad && !app.tabBars.firstMatch.exists
        func open(_ id: String) {
            let button = app.buttons[id].firstMatch
            for _ in 0..<6 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        func verify(_ id: String, _ title: String, _ tab: String, _ name: String) {
            let heading = app.staticTexts[id]
            let inline = app.navigationBars[title]
            if topTabs {
                let button = primaryTab(app, tab)
                XCTAssertTrue(heading.waitForExistence(timeout: 8))
                XCTAssertTrue(button.isHittable)
                XCTAssertEqual(heading.label, title)
                XCTAssertFalse(inline.exists)
                if button.frame.midY < app.frame.midY {
                    XCTAssertGreaterThanOrEqual(heading.frame.minY, button.frame.maxY)
                } else {
                    XCTAssertLessThanOrEqual(heading.frame.maxY, button.frame.minY)
                }
                XCTAssertTrue(app.frame.contains(heading.frame))
            } else {
                XCTAssertTrue(inline.waitForExistence(timeout: 8))
                XCTAssertFalse(heading.exists)
            }
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name + (english ? "EN" : "ZH")
            shot.lifetime = .keepAlways
            add(shot)
        }
        open("home-direction")
        verify("direction-heading", english ? "Pitch Direction" : "音高辨别", "home", "DirectionTitle")
        let settings = primaryTab(app, "settings")
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        openDataPrivacy(app)
        open("direction-file-import")
        verify("direction-import-heading", english ? "Import Pitch Direction" : "导入音高辨别记录", "settings", "ImportTitle")
    }
}
#endif
