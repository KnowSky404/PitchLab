#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DataPrivacyLayoutTests: XCTestCase {
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    private func reach(_ item: XCUIElement, in app: XCUIApplication) {
        func visible() -> Bool {
            guard item.isHittable else { return false }
            let home = primaryTab(app, "home")
            let bar = app.navigationBars.firstMatch.frame
            let lower = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
            return item.frame.midY >= bar.maxY + 4 && item.frame.midY <= lower - 4
        }
        for _ in 0..<30 where !visible() {
            if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(visible(), item.identifier)
        XCTAssertGreaterThanOrEqual(item.frame.height, 44, item.identifier)
    }

    private func open(large: Bool) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launchArguments = ["-language", large ? "zh-Hans" : "en", "-appearance", large ? "dark" : "light"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let settings = primaryTab(app, "settings")
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        XCTAssertTrue(app.segmentedControls["language"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["settings-play-a4"].exists || large)
        // Before entering the data form, no data-review operation is offered.
        for id in ["manual-sync", "direction-file-import", "files-backups", "clear-training"] {
            XCTAssertFalse(app.buttons[id].exists, id)
        }
        capture(large ? "A4-Settings-Largest" : "A4-Settings")
        openDataPrivacy(app)
        XCTAssertTrue(app.descendants(matching: .any)["offline-history"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["local-history"].firstMatch.exists)
        capture(large ? "A4-Data-Largest" : "A4-Data")
        return app
    }

    func testA4DataPrivacyAllRoutesEnglish() {
        let app = open(large: false)
        defer { app.terminate() }
        let routes = [("manual-sync", "simulated-provider"), ("direction-exchange", "simulated-provider"),
                      ("direction-file-export", ""), ("direction-file-import", "direction-import-open"),
                      ("web-file-check", "web-check-open"), ("web-restore", "restore-open"),
                      ("apple-backups", "apple-file-choose"), ("files-backups", "files-select"),
                      ("clear-training", "clear-device-practice-answers")]
        for (route, marker) in routes {
            let row = app.buttons[route].firstMatch
            reach(row, in: app)
            if marker.isEmpty {
                // Existing DirectionFileTests exercise consent and actual Files.
                // Empty history here does not fabricate any record for export.
                capture("A4-Data-Files")
                continue
            }
            row.tap()
            XCTAssertTrue(app.descendants(matching: .any)[marker].firstMatch.waitForExistence(timeout: 8), route)
            if route == "clear-training" {
                XCTAssertFalse(app.buttons["clear-confirm"].exists)
                capture("A4-Data-LocalReview")
            }
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 5), route)
            back.tap()
            XCTAssertTrue(app.navigationBars["Data and privacy"].waitForExistence(timeout: 5), route)
        }
        XCTAssertTrue(primaryTab(app, "home").isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    func testA4DataPrivacyLargestChinese() {
        let app = open(large: true)
        defer { app.terminate() }
        let clear = app.buttons["clear-training"]
        reach(clear, in: app)
        XCTAssertTrue(primaryTab(app, "settings").isHittable)
        capture("A4-Data-Largest-Scrolled")
        clear.tap()
        XCTAssertTrue(app.descendants(matching: .any)["clear-device-practice-answers"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["clear-confirm"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["数据与隐私"].waitForExistence(timeout: 5))
        XCTAssertTrue(clear.isHittable)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
    }

    func testA4DataPrivacyIPadRotationPreservesPage() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation only")
        let device = XCUIDevice.shared
        let original = device.orientation
        defer { device.orientation = original }
        device.orientation = .landscapeLeft
        let app = open(large: false)
        defer { app.terminate() }
        let title = app.navigationBars["Data and privacy"]
        let home = primaryTab(app, "home")
        func rotate(_ orientation: UIDeviceOrientation, portrait: Bool) {
            device.orientation = orientation
            let predicate = NSPredicate { _, _ in
                (portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height) &&
                    title.exists && home.isHittable
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 8), .completed)
        }
        XCTAssertGreaterThan(app.frame.width, app.frame.height)
        XCTAssertTrue(home.isHittable)
        capture("A4-Data-iPad-Landscape")
        rotate(.portrait, portrait: true)
        XCTAssertTrue(app.buttons["manual-sync"].isHittable)
        capture("A4-Data-iPad-Portrait")
        let clear = app.buttons["clear-training"]
        reach(clear, in: app)
        rotate(.landscapeLeft, portrait: false)
        reach(clear, in: app)
        clear.tap()
        XCTAssertTrue(app.descendants(matching: .any)["clear-device-practice-answers"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["clear-confirm"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
    }

    func testA4RetainedMonitorTitleFollowsAppLanguage() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = "tone"
        app.launch()
        defer { app.terminate() }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func select(_ id: String) {
            let tab = primaryTab(app, id)
            XCTAssertTrue(tab.wait(for: \.isHittable, toEqual: true, timeout: 5))
            tab.tap()
        }
        func language(_ chinese: Bool) {
            select("settings")
            let choice = app.segmentedControls["language"].buttons[chinese ? "简体中文" : "English"]
            XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 5))
            if !choice.isSelected { choice.tap() }
            XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 5))
            XCTAssertTrue(app.navigationBars[chinese ? "设置" : "Settings"].waitForExistence(timeout: 5))
        }
        func monitor(_ chinese: Bool) {
            select("training")
            let start = app.buttons["monitor-start"]
            if !start.exists {
                let row = app.buttons["monitor"]
                reach(row, in: app)
                row.tap()
            }
            XCTAssertTrue(start.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["monitor-stop"].exists)
            let title = chinese ? "音高监测" : "Pitch Monitor"
            let heading = pad ? app.staticTexts["monitor-heading"] : app.navigationBars[title]
            XCTAssertTrue(heading.waitForExistence(timeout: 5), title)
            if pad { XCTAssertEqual(heading.label, title) }
            capture(chinese ? "A4-Monitor-ZH" : "A4-Monitor-EN")
        }
        language(true)
        monitor(true)
        language(false)
        monitor(false)
        language(true)
        monitor(true)
    }
}
#endif
