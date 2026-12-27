#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class ListeningTests: XCTestCase {
    private enum Failure: Error { case missingGuard }

    private func open(_ route: String, chinese: Bool = false, home: Bool = false,
                      hold: Bool = false, large: Bool = false) throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchArguments = ["-language", chinese ? "zh-Hans" : "en", "-volume", "0.35",
                               "--pitchlab-silent-direction=" + id, "--pitchlab-silent-listening=" + id]
        if hold { app.launchArguments.append("--pitchlab-wait-for-stop=" + id) }
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        app.launch()
        guard app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 12) else {
            app.terminate()
            throw Failure.missingGuard
        }
        if !home {
            let top = UIDevice.current.userInterfaceIdiom == .pad && !app.tabBars.firstMatch.exists
            let training = top ? app.buttons["training"] : app.tabBars.buttons[chinese ? "训练" : "Training"]
            XCTAssertTrue(training.waitForExistence(timeout: 5))
            training.tap()
        }
        tap(route, in: app)
        XCTAssertTrue(app.buttons["listen-start"].waitForExistence(timeout: 6))
        return app
    }

    private func tap(_ id: String, in app: XCUIApplication) {
        let item = app.buttons[id].firstMatch
        for _ in 0..<10 where !item.isHittable {
            if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(item.isHittable, id)
        XCTAssertTrue(item.isEnabled, id)
        item.tap()
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Listening-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func ready(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 6))
        XCTAssertTrue(element.wait(for: \.isEnabled, toEqual: true, timeout: 6))
    }

    private func expectStatus(_ element: XCUIElement, _ fragment: String) {
        let condition = NSPredicate(format: "label CONTAINS %@", fragment)
        let match = XCTNSPredicateExpectation(predicate: condition, object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [match], timeout: 5), .completed)
    }

    func testAdaptiveFromHome() throws {
        let app = try open("adaptive", home: true)
        let answer = app.buttons["listen-higher"]
        let status = app.descendants(matching: .any)["adaptive-status"].firstMatch
        let reset = app.buttons["listen-reset"]
        capture("Adaptive")
        tap("listen-start", in: app)
        for i in 1...16 {
            ready(answer)
            XCTAssertFalse(app.buttons["listen-replay"].exists)
            XCTAssertFalse(status.label.contains("cents"))
            answer.tap()
            expectStatus(status, "cents")
            if i == 1 {
                XCTAssertTrue(status.label.contains("100 cents"))
                capture("Feedback")
            }
            if reset.exists {
                XCTAssertTrue(i >= 5)
                XCTAssertTrue(status.label.contains("blocked") || (i == 16 && status.label.contains("Suggested")))
                break
            }
            tap("listen-next", in: app)
        }
        XCTAssertTrue(reset.exists)
        capture("End")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["listen-start"].waitForExistence(timeout: 6))
        XCTAssertFalse(reset.exists)
    }

    func testGuidedPracticeInChinese() throws {
        let app = try open("guided", chinese: true)
        XCTAssertTrue(app.buttons["listen-two"].isSelected)
        tap("listen-three", in: app)
        XCTAssertFalse(app.buttons["listen-preview-64"].exists)
        for pitch in [60, 62, 65, 69] {
            tap("listen-preview-\(pitch)", in: app)
            ready(app.buttons["listen-start"])
            XCTAssertFalse(app.staticTexts["guided-total"].exists)
        }
        capture("Setup")
        tap("listen-start", in: app)
        let replay = app.buttons["listen-replay"]
        let answer = app.buttons["listen-note-62"]
        let status = app.descendants(matching: .any)["guided-status"].firstMatch
        for i in 1...12 {
            ready(answer)
            XCTAssertTrue(replay.label.contains("0/2"))
            if i == 1 {
                for n in 1...2 {
                    replay.tap()
                    ready(answer)
                    XCTAssertTrue(replay.label.contains("\(n)/2"))
                }
                XCTAssertFalse(replay.isEnabled)
                capture("Replay")
            }
            answer.tap()
            expectStatus(status, "实际音")
            if i < 12 { tap("listen-next", in: app) }
        }
        let total = app.staticTexts["guided-total"]
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.contains("4 / 12"))
        let wrong = app.descendants(matching: .any)["guided-row-69"].firstMatch
        XCTAssertTrue(wrong.label.contains("D4 × 4"))
        capture("Report")
        tap("逐题查看", in: app)
        XCTAssertTrue(app.staticTexts["guided-item-0"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["guided-item-0"].label.contains("你的选择 D4"))
    }

    func testGuidedAssessmentConcealment() throws {
        let app = try open("guided", home: true)
        tap("listen-assessment", in: app)
        tap("listen-start", in: app)
        let answer = app.buttons["listen-note-64"]
        let total = app.staticTexts["guided-total"]
        let status = app.descendants(matching: .any)["guided-status"].firstMatch
        for i in 1...16 {
            ready(answer)
            XCTAssertEqual(answer.label, "E4")
            XCTAssertFalse(app.buttons["listen-replay"].exists)
            XCTAssertFalse(app.buttons["listen-preview-60"].exists)
            answer.tap()
            if i < 16 {
                expectStatus(status, "submitted")
                XCTAssertFalse(total.exists)
                XCTAssertFalse(status.label.contains("Target"))
                XCTAssertFalse(status.label.contains("Correct"))
                XCTAssertFalse(app.descendants(matching: .any)["guided-row-64"].firstMatch.exists)
                if i == 1 { capture("Concealed") }
                tap("listen-next", in: app)
            }
        }
        XCTAssertTrue(total.waitForExistence(timeout: 5))
        XCTAssertTrue(total.label.contains("8 / 16"))
        capture("Assessment")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["listen-start"].waitForExistence(timeout: 6))
        XCTAssertFalse(total.exists)
    }

    func testInterruptedLargeText() throws {
        let app = try open("guided", hold: true, large: true)
        tap("listen-start", in: app)
        let answer = app.buttons["listen-note-64"]
        XCTAssertTrue(answer.waitForExistence(timeout: 6))
        XCTAssertFalse(answer.isEnabled)
        capture("Large")
        tap("listen-stop", in: app)
        let stopped = app.staticTexts["listen-stopped"].firstMatch
        XCTAssertTrue(stopped.waitForExistence(timeout: 6))
        XCTAssertTrue(stopped.label.contains("8"))
        tap("listen-start", in: app)
        XCTAssertTrue(answer.waitForExistence(timeout: 6))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(stopped.waitForExistence(timeout: 6))
        XCTAssertTrue(stopped.label.contains("8"))
        XCTAssertFalse(app.staticTexts["guided-total"].exists)
        XCTAssertFalse(answer.exists)
        XCTAssertFalse(app.staticTexts["Check your audio output and reference volume, then try again."].exists)
        capture("Stopped")
    }
}
#endif
