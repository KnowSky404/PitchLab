#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class ComparisonTests: XCTestCase {
    private enum Failure: Error { case missingGuard }

    private func launch(_ language: String, large: Bool = false, hold: Bool = false) throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchArguments = ["-language", language, "-volume", "0.35", "--pitchlab-silent-direction=" + id,
                               "--pitchlab-silent-comparison=" + id]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"] }
        if hold { app.launchArguments.append("--pitchlab-wait-for-stop=" + id) }
        app.launch()
        guard app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 10) else {
            app.terminate()
            throw Failure.missingGuard
        }
        return app
    }

    private func tab(_ app: XCUIApplication, id: String, title: String) {
        let top = UIDevice.current.userInterfaceIdiom == .pad && !app.tabBars.firstMatch.exists
        let element = top ? app.buttons[id] : app.tabBars.buttons[title]
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        element.tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<10 where !element.isHittable {
            if up { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(element.isHittable)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Comparison-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func open(_ app: XCUIApplication) {
        let link = app.buttons["comparison"].firstMatch
        reveal(link, in: app)
        link.tap()
        XCTAssertTrue(app.buttons["compare-start"].waitForExistence(timeout: 8))
    }

    func testPitchPracticeFromTraining() throws {
        let app = try launch("zh-Hans")
        tab(app, id: "training", title: "训练")
        open(app)
        let start = app.buttons["compare-start"]
        XCTAssertTrue(start.label.contains("开始并播放") && start.label.contains("35"))
        XCTAssertTrue(app.buttons["compare-pitch"].isSelected)
        XCTAssertTrue(app.buttons["compare-practice"].isSelected)
        capture("Setup")
        let example = app.buttons["compare-demo-700"]
        reveal(example, in: app)
        example.tap()
        XCTAssertTrue(example.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        XCTAssertFalse(app.staticTexts["compare-result"].exists)
        reveal(start, in: app, up: false)
        start.tap()
        let answer = app.buttons["compare-first"]
        let replay = app.buttons["compare-replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        XCTAssertTrue(replay.wait(for: \.isEnabled, toEqual: true, timeout: 6))
        replay.tap()
        for i in 1...12 {
            XCTAssertTrue(answer.wait(for: \.isEnabled, toEqual: true, timeout: 6))
            XCTAssertTrue(replay.label.contains(i == 1 ? "1/32" : "0/32"))
            answer.tap()
            let feedback = app.descendants(matching: .any)["compare-feedback-\(i)"].firstMatch
            XCTAssertTrue(feedback.waitForExistence(timeout: 5))
            XCTAssertTrue(feedback.label.contains("正确选项"))
            if i == 1 { capture("Practice") }
            if i < 12 { app.buttons["compare-next"].tap() }
        }
        XCTAssertTrue(app.staticTexts["compare-result"].waitForExistence(timeout: 5))
        let total = app.descendants(matching: .any)["compare-stat-0"].firstMatch
        XCTAssertTrue(total.label.contains("6/12"))
        XCTAssertTrue(app.descendants(matching: .any)["compare-stat-14"].firstMatch.exists)
        capture("PitchResult")
        let reset = app.buttons["compare-reset"]
        reveal(reset, in: app)
        reset.tap()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertFalse(total.exists)
    }

    func testGainAssessmentFromHome() throws {
        let app = try launch("en")
        open(app)
        app.buttons["compare-gain"].tap()
        app.buttons["compare-assessment"].tap()
        XCTAssertFalse(app.buttons["compare-difference"].exists)
        capture("GainSetup")
        app.buttons["compare-start"].tap()
        let answer = app.buttons["compare-first"]
        let next = app.buttons["compare-next"]
        let result = app.staticTexts["compare-result"]
        for i in 1...24 {
            XCTAssertTrue(answer.wait(for: \.isEnabled, toEqual: true, timeout: 6))
            XCTAssertEqual(answer.label, "First")
            XCTAssertFalse(app.buttons["compare-replay"].exists)
            answer.tap()
            if i < 24 {
                XCTAssertTrue(next.waitForExistence(timeout: 5))
                XCTAssertFalse(result.exists)
                XCTAssertFalse(app.descendants(matching: .any)["compare-feedback-\(i)"].firstMatch.exists)
                XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Correct choice'")).firstMatch.exists)
                if i == 1 { capture("Concealment") }
                next.tap()
            }
        }
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["compare-stat-0"].firstMatch.label.contains("12/24"))
        XCTAssertFalse(app.descendants(matching: .any)["compare-stat-3"].firstMatch.exists)
        capture("GainResult")
        let review = app.descendants(matching: .any)["compare-review"].firstMatch
        reveal(review, in: app)
        review.tap()
        let first = app.descendants(matching: .any)["compare-feedback-1"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("Correct choice"))
        capture("Review")
        tab(app, id: "settings", title: "Settings")
        tab(app, id: "home", title: "Home")
        XCTAssertFalse(result.exists)
        XCTAssertTrue(app.buttons["compare-start"].waitForExistence(timeout: 6))
    }

    func testLargeTextStopAndSceneLossFromExplorer() throws {
        let app = try launch("en", large: true, hold: true)
        tab(app, id: "training", title: "Training")
        let explorer = app.buttons["explorer"].firstMatch
        reveal(explorer, in: app)
        explorer.tap()
        XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 6))
        open(app)
        let start = app.buttons["compare-start"]
        reveal(start, in: app)
        capture("Large")
        start.tap()
        let stop = app.buttons["compare-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["compare-first"].isEnabled)
        reveal(stop, in: app)
        stop.tap()
        let notice = app.staticTexts["compare-missing"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("12"))
        reveal(start, in: app)
        start.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 6))
        XCTAssertFalse(notice.exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(notice.label.contains("12"))
        XCTAssertFalse(app.buttons["compare-first"].exists)
        XCTAssertFalse(app.staticTexts["compare-result"].exists)
        capture("Aborted")
    }
}
#endif
