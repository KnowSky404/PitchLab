#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class LocalClearUITests: XCTestCase {
    private let app = XCUIApplication()
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func open(_ screen: String) {
        app.launch()
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        tap(screen)
    }

    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        _ = button.waitForExistence(timeout: 2)
        for _ in 0..<10 where !button.exists || !button.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(button.isHittable, id)
        button.tap()
    }

    private func snapshot(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = "Clear" + name
        item.lifetime = .keepAlways
        add(item)
    }

    func testPreviewExpiresAndOnlyConfirmedImportedModeIsRemoved() {
        continueAfterFailure = false
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en"]
        app.launchEnvironment["PITCHLAB_TEST_APPLE_BACKUP"] = """
        {"format":"pitchlab-apple-history","version":1,"entries":[
        {"id":"00000000-0000-4000-8000-000000000001","mode":"practice",
        "version":1,"completedAt":1800000000123,"level":1200,"correct":7},
        {"id":"00000000-0000-4000-8000-000000000002","mode":"assessment",
        "version":1,"completedAt":1800000000124,"level":1200,"correct":12}]}
        """
        open("apple-backups")
        tap("apple-file-choose")
        tap("apple-file-confirm")
        XCTAssertTrue(app.staticTexts["apple-file-notice"].waitForExistence(timeout: 7))
        XCTAssertTrue(app.buttons["apple-file-backup"].isEnabled)
        app.terminate()
        open("clear-training")
        let choice = "clear-scores-practice-scores"
        let reviewed = app.staticTexts["clear-selection"]
        let result = app.staticTexts["clear-result"]
        tap(choice)
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["clear-count-scores"].label, "1")
        XCTAssertEqual(app.staticTexts["clear-count-answers"].label, "0")
        snapshot("Review")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.buttons["clear-device-practice-answers"].waitForExistence(timeout: 7))
        XCTAssertFalse(reviewed.exists)
        tap(choice)
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        tap("clear-confirm")
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, pad ? "已清除所选本机数据。" : "Selected local data cleared.")
        snapshot("Result")
        app.terminate()
        open("clear-training")
        tap(choice)
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertEqual(result.label, pad ? "此类别中没有符合条件的记录。" : "No matching records in this group.")
        XCTAssertFalse(app.buttons["clear-confirm"].exists)
        tap("clear-scores-assessment-scores")
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["clear-count-scores"].label, "1")
        tap("clear-cancel")
        XCTAssertFalse(result.exists)
    }
}
#endif
