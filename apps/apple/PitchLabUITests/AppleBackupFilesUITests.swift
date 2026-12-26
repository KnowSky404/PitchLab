#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class AppleBackupFilesUITests: XCTestCase {
    private let app = XCUIApplication()
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func open(sample: Bool) {
        continueAfterFailure = false
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en"]
        if sample {
            app.launchEnvironment["PITCHLAB_TEST_APPLE_BACKUP"] = """
            {"format":"pitchlab-apple-history","version":1,"entries":[
            {"id":"00000000-0000-4000-8000-000000000001","mode":"practice",
            "version":1,"completedAt":1800000000123,"level":1200,"correct":7}]}
            """
        }
        app.launch()
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        tap("apple-backups")
        XCTAssertTrue(app.buttons["apple-file-choose"].waitForExistence(timeout: 6))
    }

    private func tap(_ id: String) {
        let item = app.buttons[id].firstMatch
        for _ in 0..<6 where !item.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(item.isHittable, id)
        item.tap()
    }

    private func snapshot(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "AppleFile" + name
        image.lifetime = .keepAlways
        add(image)
    }

    private func cancelPicker() {
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"] as NSArray)).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(app.buttons["apple-file-choose"].wait(for: \.isHittable, toEqual: true, timeout: 8))
    }

    func testFilesPickerCancellation() {
        open(sample: false)
        tap("apple-file-choose")
        cancelPicker()
        XCTAssertFalse(app.buttons["apple-file-confirm"].exists)
        XCTAssertFalse(app.buttons["apple-file-backup"].isEnabled)
    }

    func testReviewRestoreRepeatThenCancelExport() {
        open(sample: true)
        let backup = app.buttons["apple-file-backup"].firstMatch
        let count = app.staticTexts["apple-file-new"].firstMatch
        let confirm = app.buttons["apple-file-confirm"].firstMatch
        XCTAssertFalse(backup.isEnabled)
        tap("apple-file-choose")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("1"))
        snapshot("Preview")
        tap("apple-file-cancel")
        XCTAssertFalse(backup.isEnabled)
        tap("apple-file-choose")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(backup.waitForExistence(timeout: 6))
        XCTAssertFalse(backup.isEnabled)
        XCTAssertFalse(confirm.exists)
        tap("apple-file-choose")
        tap("apple-file-confirm")
        XCTAssertTrue(app.staticTexts["apple-file-notice"].waitForExistence(timeout: 5))
        XCTAssertTrue(backup.isEnabled)
        tap("apple-file-choose")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.label.contains("0"))
        XCTAssertFalse(confirm.exists)
        snapshot("Duplicate")
        tap("apple-file-cancel")
        tap("apple-file-backup")
        XCTAssertTrue(app.staticTexts["apple-file-count"].waitForExistence(timeout: 6))
        snapshot("Backup")
        tap("apple-file-confirm")
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        cancelPicker()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launch()
        let history = pad ? app.buttons["history"] : app.tabBars.buttons["History"]
        XCTAssertTrue(history.waitForExistence(timeout: 15))
        history.tap()
        let rows = app.descendants(matching: .any).matching(identifier: "history-practice")
        let row = rows.firstMatch
        for _ in 0..<5 where !row.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 1)
        snapshot("History")
    }
}
#endif
