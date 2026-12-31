#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class MonitorTests: XCTestCase {
    func testSyntheticMonitorDoesNotStartOrResumeWithoutAction() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en", "-appearance", "light"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = "tone"
        app.launch()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func tab(_ id: String, label: String) -> XCUIElement {
            primaryTab(app, id)
        }
        let training = tab("training", label: "Training")
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        let entry = app.buttons["monitor"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        for _ in 0..<10 where !entry.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        let start = app.buttons["monitor-start"]
        let reading = app.descendants(matching: .any)["monitor-nearest-note"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["monitor-synthetic"].exists)
        if pad {
            let title = app.staticTexts["monitor-heading"]
            XCTAssertTrue(title.waitForExistence(timeout: 5))
            if training.frame.midY < app.frame.midY {
                XCTAssertGreaterThanOrEqual(title.frame.minY, training.frame.maxY)
            } else {
                XCTAssertLessThanOrEqual(title.frame.maxY, training.frame.minY)
            }
        }
        XCTAssertFalse(reading.exists)
        let picker = app.buttons["monitor-note-picker"]
        for _ in 0..<3 where !picker.isHittable { app.swipeUp() }
        XCTAssertTrue(picker.isHittable)
        picker.tap()
        let lowC = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "C2")).firstMatch
        XCTAssertTrue(lowC.waitForExistence(timeout: 5))
        lowC.tap()
        for _ in 0..<3 where !start.isHittable { app.swipeDown() }
        start.tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        XCTAssertEqual(reading.value as? String, "A4")
        let sharp = app.staticTexts["Sharp, ease down"]
        for _ in 0..<3 where !sharp.exists { app.swipeUp() }
        XCTAssertTrue(sharp.waitForExistence(timeout: 5))

        let save = app.buttons["monitor-save"]
        for _ in 0..<3 where !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.isHittable)
        save.tap()
        let use = app.buttons["monitor-use"]
        for _ in 0..<3 where !use.isHittable { app.swipeUp() }
        XCTAssertTrue(use.isHittable)
        use.tap()
        for _ in 0..<4 where !reading.isHittable { app.swipeDown() }
        XCTAssertTrue(app.staticTexts["In range, hold steady"].waitForExistence(timeout: 5))
        let trace = app.descendants(matching: .any)["monitor-trace"].firstMatch
        XCTAssertTrue(trace.waitForExistence(timeout: 5))
        XCTAssertTrue(trace.label.contains("Range"))
        XCTAssertTrue(trace.label.contains("200"))
        if pad {
            // Restore the top after using the anchor so the measured rows,
            // heading and persistent stop button are visible together.
            app.swipeDown()
            let title = app.staticTexts["monitor-heading"]
            if training.frame.midY < app.frame.midY {
                XCTAssertGreaterThanOrEqual(title.frame.minY, training.frame.maxY)
            } else {
                XCTAssertLessThanOrEqual(title.frame.maxY, training.frame.minY)
            }
            XCTAssertTrue(app.buttons["monitor-stop"].isHittable)
        }
        capture("Target")
        for _ in 0..<3 where !trace.isHittable { app.swipeUp() }
        XCTAssertTrue(trace.isHittable)
        XCTAssertTrue(app.buttons["monitor-stop"].isHittable)
        capture("Trace")
        tab("home", label: "Home").tap()
        training.tap()
        if entry.isHittable { entry.tap() }
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(reading.exists)
        start.tap()
        XCTAssertTrue(reading.waitForExistence(timeout: 5))
        let stop = app.buttons["monitor-stop"]
        for _ in 0..<3 where !stop.isHittable { app.swipeDown() }
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(reading.exists)
        let forget = app.buttons["monitor-forget"]
        for _ in 0..<3 where !forget.isHittable { app.swipeUp() }
        forget.tap()
        XCTAssertFalse(use.exists)
    }

    func testSyntheticDenialLeavesMicrophoneOff() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "zh-Hans", "-appearance", "dark"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = "deny"
        app.launch()
        let training = primaryTab(app, "training")
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        let entry = app.buttons["monitor"]
        for _ in 0..<10 where !entry.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        XCTAssertTrue(app.staticTexts["monitor-synthetic"].waitForExistence(timeout: 5))
        app.buttons["monitor-start"].tap()
        let status = app.staticTexts["monitor-status"]
        XCTAssertTrue(status.label.contains("拒绝"))
        XCTAssertFalse(app.buttons["monitor-stop"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["monitor-nearest-note"].exists)
        capture("Denial")
    }

    private func openSynthetic(large: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = "tone"
        app.launchArguments = ["-language", large ? "zh-Hans" : "en", "-appearance", large ? "dark" : "light"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launch()
        let training = primaryTab(app, "training")
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        reveal(app.buttons["monitor"], in: app)
        app.buttons["monitor"].tap()
        XCTAssertTrue(app.staticTexts["monitor-synthetic"].waitForExistence(timeout: 5))
        return app
    }

    private func reveal(_ item: XCUIElement, in app: XCUIApplication) {
        func visible() -> Bool {
            guard item.isHittable else { return false }
            let home = primaryTab(app, "home")
            let bottom = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
            return item.frame.midY < bottom - 4
        }
        for _ in 0..<30 where !visible() {
            if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(visible(), item.identifier)
    }

    func testA3MonitorLargestTextExplicitStartStop() {
        let app = openSynthetic(large: true)
        let home = primaryTab(app, "home")
        let start = app.buttons["monitor-start"]
        let stop = app.buttons["monitor-stop"]
        let note = app.descendants(matching: .any)["monitor-nearest-note"].firstMatch
        XCTAssertTrue(home.exists)
        XCTAssertFalse(note.exists)
        XCTAssertFalse(stop.exists)
        reveal(start, in: app)
        XCTAssertGreaterThanOrEqual(start.frame.height, 44)
        capture("A3-Largest-Idle")
        start.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "A4")
        XCTAssertTrue(home.exists)
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(stop.label.isEmpty)
        let metric = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "估计音高")).firstMatch
        XCTAssertTrue(metric.waitForExistence(timeout: 5))
        XCTAssertTrue((metric.value as? String)?.contains("440") == true)
        reveal(metric, in: app)
        XCTAssertTrue(stop.isHittable)
        capture("A3-Largest-Live")
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(note.exists)
        XCTAssertFalse(stop.exists)
        XCTAssertTrue(home.exists)
    }

    func testA3MonitorIPadRotationRetainsFreeTool() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation only")
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = openSynthetic()
        let home = primaryTab(app, "home")
        let start = app.buttons["monitor-start"]
        let stop = app.buttons["monitor-stop"]
        let note = app.descendants(matching: .any)["monitor-nearest-note"].firstMatch
        XCTAssertTrue(home.exists)
        XCTAssertFalse(note.exists)
        reveal(start, in: app)
        start.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.value as? String, "A4")
        XCTAssertTrue(home.exists)
        XCTAssertTrue(stop.isHittable)
        capture("A3-Pad-Landscape")
        XCUIDevice.shared.orientation = .portrait
        let orientation = NSPredicate { _, _ in app.frame.height > app.frame.width && stop.isHittable }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: orientation, object: nil)], timeout: 8), .completed)
        XCTAssertTrue(home.exists)
        XCTAssertTrue(note.exists)
        XCTAssertEqual(note.value as? String, "A4")
        capture("A3-Pad-Portrait")
        stop.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(note.exists)
        XCTAssertTrue(home.exists)
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "Monitor" + name
        image.lifetime = .keepAlways
        add(image)
    }
}
#endif
