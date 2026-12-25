#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class SettingsReferenceTests: XCTestCase {
    func testSilentA4English() {
        preview(language: "en", tab: "Settings", playLabel: "Play A4 (440 Hz)", stopLabel: "Stop A4")
    }

    func testSilentA4Chinese() {
        preview(language: "zh-Hans", tab: "设置", playLabel: "试听 A4（440 Hz）", stopLabel: "停止试听 A4")
    }

    private func preview(language: String, tab: String, playLabel: String, stopLabel: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", language, "--pitchlab-silent-direction=" + session]
        app.launch()
        defer { app.terminate() }
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
            XCTFail("Silent output unavailable. No playback requested.")
            return
        }

        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons[tab]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        settings.tap()
        let play = app.buttons["settings-play-a4"]
        let stop = app.buttons["settings-stop-a4"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        for _ in 0..<2 where !play.isHittable { app.swipeUp() }
        XCTAssertTrue(play.isHittable)
        XCTAssertEqual(play.label, playLabel)
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "SettingsA4-" + language
        image.lifetime = .keepAlways
        add(image)
        XCTAssertFalse(stop.exists)

        // Use distinct controls so a late Stop tap cannot start a second tone.
        play.tap()
        stop.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 3))
        XCTAssertFalse(app.descendants(matching: .any)["settings-a4-error"].firstMatch.exists)

        play.tap()
        XCTAssertEqual(stop.label, stopLabel)
        XCTAssertTrue(play.waitForExistence(timeout: 4))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.descendants(matching: .any)["settings-a4-error"].firstMatch.exists)
    }
}
#endif
