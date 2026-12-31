#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DirectionFileTests: XCTestCase {
    func testReviewThenCancelFilesWithoutSaving() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let sample = folder.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        app.launchEnvironment["PITCHLAB_EXCHANGE_SAMPLE"] = try String(contentsOf: sample, encoding: .utf8)
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans"]
        app.launch()
        func settings() {
            let button = primaryTab(app, "settings")
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
            openDataPrivacy(app)
        }
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            for _ in 0..<4 where !button.isHittable { app.swipeUp() }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        settings()
        tap("direction-exchange")
        XCTAssertTrue(app.descendants(matching: .any)["simulated-provider"].firstMatch.waitForExistence(timeout: 8))
        tap("manual-download")
        // A large-text Form materializes its last section only after scrolling.
        let confirm = app.buttons["manual-confirm"]
        for _ in 0..<3 where !confirm.exists { app.swipeUp() }
        XCTAssertTrue(confirm.waitForExistence(timeout: 8))
        tap("manual-confirm")
        let notice = app.staticTexts["manual-notice"]
        for _ in 0..<3 where !notice.exists { app.swipeDown() }
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        settings()
        let alert = app.alerts.firstMatch
        func preview() {
            tap("direction-file-export")
            XCTAssertTrue(alert.waitForExistence(timeout: 6))
            let message = alert.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ AND label CONTAINS %@ AND label CONTAINS %@",
                pad ? "Apple summaries · 1" : "Apple 摘要 1 条",
                pad ? "Web sessions with full trials · 1" : "网页训练 1 轮（含每题详情）", "pitchlab-direction.json"
            )).firstMatch
            XCTAssertTrue(message.exists)
            XCTAssertTrue(message.label.contains(pad ? "plaintext" : "明文"))
            XCTAssertTrue(message.label.contains(pad ? "destination may sync" : "目标位置可能同步"))
        }
        preview()
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "DirectionFileReview"
        image.lifetime = .keepAlways
        add(image)
        alert.buttons[pad ? "Cancel" : "取消"].firstMatch.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        preview()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        preview()
        alert.buttons[pad ? "Continue to Files" : "继续选择文件位置"].firstMatch.tap()
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let cancel = try XCTUnwrap(app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Cancel", "取消"] as NSArray
        )).allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.width >= 24 }))
        cancel.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        preview()
        alert.buttons[pad ? "Cancel" : "取消"].firstMatch.tap()
    }
}
#endif
