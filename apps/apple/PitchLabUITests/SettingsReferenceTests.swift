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

    func testSilentA4CancelsWhenLeavingChangingVolumeOrResigningActive() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", "en", "--pitchlab-silent-direction=" + session,
                               "--pitchlab-wait-for-stop=" + session]
        app.launch()
        defer { app.terminate() }
        let marker = app.staticTexts["silent-direction-" + session]
        guard marker.waitForExistence(timeout: 10) else {
            return XCTFail("Silent output unavailable. No playback requested.")
        }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["Settings"]
        let home = pad ? app.buttons["home"] : app.tabBars.buttons["Home"]
        let play = app.buttons["settings-play-a4"]
        let stop = app.buttons["settings-stop-a4"]
        let failure = app.descendants(matching: .any)["settings-a4-error"].firstMatch
        settings.tap()
        func startPendingPreview() -> ContinuousClock.Instant {
            XCTAssertTrue(play.waitForExistence(timeout: 5))
            for _ in 0..<2 where !play.isHittable { app.swipeUp() }
            let start = ContinuousClock.now
            play.tap()
            XCTAssertTrue(stop.waitForExistence(timeout: 3))
            // Outlive the normal silent callback before testing cancellation.
            XCTAssertFalse(play.waitForExistence(timeout: 1.3))
            XCTAssertTrue(stop.exists)
            return start
        }
        func checkStopped(_ start: ContinuousClock.Instant) {
            XCTAssertTrue(play.waitForExistence(timeout: 4))
            XCTAssertTrue(play.isEnabled)
            XCTAssertFalse(stop.exists)
            XCTAssertFalse(failure.exists)
            XCTAssertLessThan(start.duration(to: .now), .seconds(20))
        }
        let departure = startPendingPreview()
        home.tap()
        XCTAssertTrue(marker.waitForExistence(timeout: 5))
        settings.tap()
        checkStopped(departure)

        let volumeChange = startPendingPreview()
        let slider = app.sliders.firstMatch
        let before = try XCTUnwrap(slider.value as? String)
        slider.adjust(toNormalizedSliderPosition: slider.normalizedSliderPosition > 0.5 ? 0.2 : 0.7)
        XCTAssertNotEqual(slider.value as? String, before)
        checkStopped(volumeChange)

        let inactivity = startPendingPreview()
        XCUIDevice.shared.press(.home)
        app.activate()
        checkStopped(inactivity)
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
