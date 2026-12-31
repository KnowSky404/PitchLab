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
        app.launchArguments = ["-language", language, "-appearance", language == "zh-Hans" ? "dark" : "light", "-volume", "0.35", "--pitchlab-silent-direction=" + id,
                               "--pitchlab-silent-comparison=" + id]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        if hold { app.launchArguments.append("--pitchlab-wait-for-stop=" + id) }
        app.launch()
        guard app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 10) else {
            app.terminate()
            throw Failure.missingGuard
        }
        return app
    }

    private func tab(_ app: XCUIApplication, id: String, title: String) {
        let element = primaryTab(app, id)
        XCTAssertTrue(element.waitForExistence(timeout: 5))
        element.tap()
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        func visible() -> Bool {
            guard element.isHittable else { return false }
            let home = primaryTab(app, "home")
            let bottom = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
            return element.frame.midY < bottom - 4
        }
        for _ in 0..<30 where !visible() {
            if element.exists {
                if element.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            } else if up { app.swipeUp(velocity: .slow) }
            else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(visible(), element.identifier)
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Comparison-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }


    private func reach(_ item: XCUIElement, _ app: XCUIApplication) {
        reveal(item, in: app)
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
            reach(link, app)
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
        if !link.exists { tab(app, id: "training", title: "Training") }
        reveal(link, in: app)
        link.tap()
        XCTAssertTrue(app.buttons["compare-start"].waitForExistence(timeout: 8))
    }

    func testA2ComparisonFocusGeometryAndStop() throws {
        for assessment in [false, true] {
            let app = try launch("en")
            let home = primaryTab(app, "home")
            open(app)
            if assessment {
                let gain = app.buttons["compare-gain"]
                reveal(gain, in: app)
                gain.tap()
                let mode = app.buttons["compare-assessment"]
                reveal(mode, in: app)
                mode.tap()
            }
            let start = app.buttons["compare-start"]
            reveal(start, in: app)
            capture(assessment ? "A2-assessment-setup" : "A2-practice-setup")
            start.tap()
            let answer = app.buttons["compare-first"]
            let other = app.buttons["compare-second"]
            let result = app.staticTexts["compare-result"]
            let progress = app.descendants(matching: .any)["compare-progress"].firstMatch
            let feedback = app.descendants(matching: .any)["compare-feedback-1"].firstMatch
            XCTAssertTrue(answer.wait(for: \.isEnabled, toEqual: true, timeout: 8))
            XCTAssertTrue(answer.isHittable)
            XCTAssertGreaterThanOrEqual(answer.frame.height, 44)
            XCTAssertFalse(home.exists)
            XCTAssertFalse(feedback.exists)
            XCTAssertFalse(result.exists)
            XCTAssertTrue(progress.label.contains(assessment ? "1 / 24" : "1 / 12"))
            XCTAssertEqual(app.buttons["compare-replay"].exists, !assessment)
            let before = answer.frame
            let beforeOther = other.frame
            capture(assessment ? "A2-assessment-ready" : "A2-practice-ready")
            answer.doubleTap()
            let next = app.buttons["compare-next"]
            XCTAssertTrue(next.waitForExistence(timeout: 5))
            XCTAssertTrue(next.isHittable)
            XCTAssertTrue(answer.exists)
            XCTAssertFalse(answer.isEnabled)
            XCTAssertTrue(other.exists)
            XCTAssertFalse(other.isEnabled)
            XCTAssertEqual(answer.frame.midY, before.midY, accuracy: 8)
            XCTAssertEqual(other.frame.midY, beforeOther.midY, accuracy: 8)
            XCTAssertEqual(feedback.exists, !assessment)
            XCTAssertFalse(home.exists)
            XCTAssertFalse(result.exists)
            XCTAssertFalse(progress.label.contains("Correct"))
            XCTAssertFalse(progress.label.contains("Incorrect"))
            XCTAssertTrue(progress.label.contains(assessment ? "1 / 24" : "1 / 12"))
            capture(assessment ? "A2-assessment-submitted" : "A2-practice-feedback")
            let stop = app.buttons["compare-stop"]
            reveal(stop, in: app)
            stop.tap()
            let missing = app.staticTexts["compare-missing"]
            XCTAssertTrue(missing.waitForExistence(timeout: 5))
            XCTAssertTrue(missing.label.contains(assessment ? "23" : "11"))
            XCTAssertTrue(home.waitForExistence(timeout: 5))
            XCTAssertFalse(answer.exists)
            XCTAssertFalse(feedback.exists)
            XCTAssertFalse(result.exists)
            XCTAssertFalse(app.buttons["records-read"].exists)
            app.terminate()
        }
    }

    func testA2ComparisonIPadRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation only")
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch("en")
        defer { app.terminate() }
        open(app)
        let start = app.buttons["compare-start"]
        reveal(start, in: app)
        start.tap()
        let answer = app.buttons["compare-first"]
        let other = app.buttons["compare-second"]
        let replay = app.buttons["compare-replay"]
        let next = app.buttons["compare-next"]
        let progress = app.descendants(matching: .any)["compare-progress"].firstMatch
        let home = primaryTab(app, "home")
        XCTAssertTrue(answer.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        XCTAssertTrue(progress.label.contains("1 / 12"))
        XCTAssertTrue(replay.label.contains("0/32"))
        XCTAssertFalse(home.exists)
        capture("A2-pad-landscape")
        func rotate(_ orientation: UIDeviceOrientation, portrait: Bool, target: XCUIElement) {
            XCUIDevice.shared.orientation = orientation
            let predicate = NSPredicate { _, _ in
                (portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height)
                    && target.isHittable
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 8), .completed)
            var old = target.frame
            for _ in 0..<8 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                let frame = target.frame
                if old == frame { break }
                old = frame
            }
        }
        rotate(.portrait, portrait: true, target: answer)
        XCTAssertTrue(answer.isEnabled)
        XCTAssertTrue(other.isEnabled)
        XCTAssertTrue(progress.label.contains("1 / 12"))
        XCTAssertTrue(replay.label.contains("0/32"))
        XCTAssertFalse(home.exists)
        capture("A2-pad-portrait")
        answer.tap()
        let feedback = app.descendants(matching: .any)["compare-feedback-1"].firstMatch
        XCTAssertTrue(feedback.waitForExistence(timeout: 5))
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        rotate(.landscapeLeft, portrait: false, target: next)
        XCTAssertFalse(answer.isEnabled)
        XCTAssertTrue(feedback.exists)
        XCTAssertTrue(progress.label.contains("1 / 12"))
        XCTAssertFalse(home.exists)
        capture("A2-pad-feedback")
        app.buttons["compare-stop"].tap()
        XCTAssertTrue(app.staticTexts["compare-missing"].waitForExistence(timeout: 5))
        XCTAssertTrue(home.waitForExistence(timeout: 5))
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

    func testGainAssessmentFromDirectory() throws {
        let app = try launch("en")
        open(app)
        app.buttons["compare-gain"].tap()
        app.buttons["compare-assessment"].tap()
        XCTAssertFalse(app.buttons["compare-difference"].exists)
        capture("GainSetup")
        reveal(app.buttons["compare-start"], in: app)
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
        tab(app, id: "training", title: "Training")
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
