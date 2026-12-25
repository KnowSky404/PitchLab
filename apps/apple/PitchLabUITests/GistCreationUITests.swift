#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class GistCreationUITests: XCTestCase {
    func testSimulatedNewBackupRequiresApprovalAndCanBeFoundAgain() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launchEnvironment["PITCHLAB_EMPTY_GIST_FIXTURE"] = "1"
        app.launch()
        defer { app.terminate() }
        func item(_ id: String) -> XCUIElement {
            app.descendants(matching: .any)[id].firstMatch
        }
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            for _ in 0..<4 where !button.isHittable {
                if button.exists && button.frame.midY < 120 { app.swipeDown() }
                else { app.swipeUp() }
            }
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        let settings = pad ? app.buttons["settings"] : app.tabBars.buttons["设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 15))
        settings.tap()
        tap("manual-sync")
        guard item("simulated-provider").waitForExistence(timeout: 10) else {
            return XCTFail("Simulated transport is unavailable. No provider request attempted.")
        }
        // Seed a device summary through the existing synthetic explicit-ID download.
        tap("manual-download")
        XCTAssertTrue(app.buttons["manual-confirm"].waitForExistence(timeout: 8))
        tap("manual-confirm")
        XCTAssertTrue(item("manual-notice").waitForExistence(timeout: 8))
        tap("gist-create-preview")
        XCTAssertTrue(item("gist-create-count").waitForExistence(timeout: 8))
        XCTAssertTrue(item("gist-create-count").label.contains("1"))
        let owner = item("gist-create-account")
        XCTAssertTrue((owner.label + (owner.value as? String ?? "")).contains("42"))
        tap("gist-create-cancel")
        tap("gist-create-preview")
        XCTAssertTrue(item("gist-create-count").waitForExistence(timeout: 8))
        tap("gist-create-confirm")
        let address = app.textFields["manual-address"]
        XCTAssertTrue(address.waitForExistence(timeout: 8))
        XCTAssertEqual(address.value as? String, "bb123")
        XCTAssertFalse(app.buttons["gist-create-preview"].exists)
        address.tap()
        for _ in 0..<5 { address.typeText(XCUIKeyboardKey.delete.rawValue) }
        tap("gist-search")
        let result = app.buttons["gist-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertEqual(result.label, "bb123")
        XCTAssertFalse(app.buttons["gist-create-confirm"].exists)
    }
}
#endif
