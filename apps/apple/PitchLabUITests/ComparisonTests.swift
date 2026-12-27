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


    private func reach(_ item: XCUIElement, _ app: XCUIApplication) {
        for _ in 0..<10 where !item.isHittable {
            if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(item.isHittable, item.identifier)
    }

    private func action(_ id: String, _ app: XCUIApplication) {
        let button = app.buttons["records-" + id].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 8), id)
        reach(button, app)
        button.tap()
    }

    private func toggle(_ id: String, _ app: XCUIApplication) {
        let item = app.switches["records-" + id].firstMatch
        reach(item, app)
        let embedded = item.switches.firstMatch
        (embedded.exists ? embedded : item).tap()
    }

    private func authorize(_ app: XCUIApplication) {
        let read = app.buttons["records-read"].firstMatch
        XCTAssertTrue(read.waitForExistence(timeout: 6))
        XCTAssertFalse(read.isEnabled)
        toggle("grant", app)
        XCTAssertTrue(read.wait(for: \.isEnabled, toEqual: true, timeout: 4))
        action("read", app)
    }

    // Only seeded local storage on an explicitly isolated, disposable simulator.
    func testReviewedComparisonFiles() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PITCHLAB_FILES_FIXTURE"] == "isolated")
        let app = try launch("en")
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let total = app.staticTexts["records-total"]
        let notice = app.staticTexts["records-notice"]
        let confirm = app.buttons["records-confirm"]
        let first = "00000000-0000-4000-8000-000000000001"
        @MainActor func enter() {
            tab(app, id: "history", title: "History")
            let link = app.buttons["comparison-files"].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 8))
            link.tap()
            authorize(app)
            XCTAssertTrue(total.waitForExistence(timeout: 8))
        }
        @MainActor func pick() {
            action("import", app)
            let local = app.staticTexts[pad ? "On My iPad" : "On My iPhone"].firstMatch
            let item = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "ComparisonFixture")).firstMatch
            let browse = app.buttons["Browse"].firstMatch
            let browseTab = app.tabBars.buttons["Browse"].firstMatch
            XCTAssertTrue(app.descendants(matching: .any)["Cancel"].firstMatch.waitForExistence(timeout: 35))
            if !item.exists && !local.exists && browseTab.exists { browseTab.tap() }
            if !item.exists && !local.exists && browse.isHittable { browse.tap() }
            if !item.exists && local.waitForExistence(timeout: 3) && local.isHittable { local.tap() }
            XCTAssertTrue(item.waitForExistence(timeout: 8))
            let ready = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@",
                                                       "ComparisonFixture.json,", "KB")).firstMatch
            XCTAssertTrue(ready.wait(for: \.isHittable, toEqual: true, timeout: 12))
            ready.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            let open = app.buttons["Open"].firstMatch
            if open.waitForExistence(timeout: 1) && open.isHittable { open.tap() }
            XCTAssertTrue(item.waitForNonExistence(timeout: 6))
        }
        enter()
        XCTAssertTrue(total.label.contains("Blocks · 0"))
        pick()
        XCTAssertTrue(app.staticTexts["records-new"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["records-new"].label.contains("2"))
        capture("Restore")
        action("cancel", app)
        authorize(app)
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        XCTAssertTrue(total.label.contains("Blocks · 0"))
        pick()
        action("confirm", app)
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(notice.label.contains("updated"))
        app.terminate()
        app.launch()
        enter()
        XCTAssertTrue(total.label.contains("Blocks · 2"))
        pick()
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        XCTAssertTrue(notice.label.contains("Already stored"))
        authorize(app)
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["records-selected"].isEnabled)
        toggle("select-" + first, app)
        XCTAssertTrue(total.label.contains("Selected · 1"))
        capture("Library")
        action("selected", app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        capture("Export")
        action("confirm", app)
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        authorize(app)
        action("all", app)
        XCTAssertTrue(confirm.waitForExistence(timeout: 6))
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 8))
        authorize(app)
        action("delete-" + first, app)
        action("confirm", app)
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        authorize(app)
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        XCTAssertTrue(total.label.contains("Blocks · 1"))
        action("clear", app)
        action("confirm", app)
        XCTAssertTrue(notice.waitForExistence(timeout: 8))
        authorize(app)
        XCTAssertTrue(total.waitForExistence(timeout: 8))
        XCTAssertTrue(total.label.contains("Blocks · 0"))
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
        authorize(app)
        action("cancel", app)
        authorize(app)
        action("confirm", app)
        let message = app.staticTexts["records-notice"]
        XCTAssertTrue(message.waitForExistence(timeout: 6))
        XCTAssertTrue(message.label.contains("已保存到本机"))
        authorize(app)
        XCTAssertTrue(message.waitForExistence(timeout: 6))
        XCTAssertTrue(message.label.contains("已存在相同记录"))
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
