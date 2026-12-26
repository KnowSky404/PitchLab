#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DirectionAttemptUITests: XCTestCase {
    private let app = XCUIApplication()
    private let session = UUID().uuidString
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func launch(holding: Bool = false) throws {
        continueAfterFailure = false
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans", "--pitchlab-silent-direction=" + session]
        if holding { app.launchArguments.append("--pitchlab-wait-for-stop=" + session) }
        app.launch()
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 12) else {
            app.terminate()
            XCTFail("Missing explicit silent fixture")
            return
        }
    }

    private func tap(_ item: XCUIElement, back: Bool = false) {
        for _ in 0..<8 where !item.isHittable {
            if back { app.swipeDown(velocity: .slow) } else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(item.isHittable)
        item.tap()
    }

    private func history() {
        let tab = pad ? app.descendants(matching: .any)["history"].firstMatch : app.tabBars.buttons["记录"]
        XCTAssertTrue(tab.waitForExistence(timeout: 6))
        tab.tap()
    }

    private func start() {
        tap(app.buttons["home-direction"])
        enable("keep-attempt")
        tap(app.buttons["start-round"], back: true)
    }

    private func enable(_ id: String) {
        let option = app.switches[id].firstMatch
        for _ in 0..<9 where !option.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(option.isHittable)
        XCTAssertEqual(option.value as? String, "0")
        option.switches.firstMatch.tap()
        // Allow the accessibility value to propagate without sending a
        // second tap or assuming consent on a missed interaction.
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed)
        XCTAssertEqual(option.value as? String, "1")
    }

    private func selectAssessment() {
        tap(app.segmentedControls.buttons.element(boundBy: 1), back: true)
        XCTAssertTrue(app.switches["keep-attempt"].firstMatch.waitForNonExistence(timeout: 5))
        enable("keep-assessment")
        tap(app.buttons["start-round"], back: true)
    }

    private func assessmentProgress(_ kind: String, title: String, counts: String) {
        let row = app.descendants(matching: .any)["assessment-attempt-" + kind].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains(title), row.label)
        XCTAssertTrue(row.label.contains(counts), row.label)
        XCTAssertTrue(row.label.contains(pad ? "Unanswered" : "未作答"), row.label)
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].firstMatch.exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        XCTAssertFalse(app.buttons["pause-resume"].exists)
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        let delete = app.buttons["assessment-attempt-delete"].firstMatch
        for _ in 0..<4 where !delete.isHittable || delete.frame.maxY > app.frame.maxY - 104 {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(delete.isHittable)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "Assessment-" + kind
        capture.lifetime = .keepAlways
        add(capture)
    }

    func testAssessmentSceneLossSavesOnlyCountsAndConfirmedDeletion() throws {
        try launch()
        tap(app.buttons["home-direction"])
        selectAssessment()
        XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        tap(app.buttons["higher"])
        XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].firstMatch.exists)
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["next-pair"].exists)
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        app.terminate()
        try launch()
        history()
        assessmentProgress("abandoned", title: pad ? "Abandoned round" : "本轮提前结束", counts: "1 / 20")
        tap(app.buttons["assessment-attempt-delete"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "Cancel" : "取消"].firstMatch.tap()
        tap(app.buttons["assessment-attempt-delete"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "Delete checkpoint" : "删除进度记录"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[pad ? "No sessions yet" : "还没有训练记录"].waitForExistence(timeout: 6))
    }

    func testAssessmentCannotInheritPracticeConsentOrRetryAfterCancellation() throws {
        try launch(holding: true)
        tap(app.buttons["home-direction"])
        enable("keep-attempt")
        selectAssessment()
        XCTAssertTrue(app.staticTexts["playing-pair"].waitForExistence(timeout: 5))
        tap(app.buttons["stop-pair"])
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        XCTAssertFalse(app.buttons["pause-practice"].exists)
        tap(app.buttons["reset-round"])
        let option = app.switches["keep-assessment"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        XCTAssertEqual(option.value as? String, "0")
        history()
        assessmentProgress("invalid", title: pad ? "Invalid round" : "本轮无效", counts: "0 / 20")
        XCTAssertFalse(app.buttons["attempt-delete"].exists)
    }

    private func progress(_ kind: String, name: String) {
        let row = app.descendants(matching: .any)["attempt-" + kind].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        XCTAssertTrue(row.label.contains(name), row.label)
        XCTAssertTrue(row.label.contains(pad ? "Unanswered" : "未作答"), row.label)
        XCTAssertFalse(app.descendants(matching: .any)["history-practice"].firstMatch.exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        if !app.buttons["attempt-delete"].firstMatch.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["attempt-delete"].firstMatch.isHittable)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "Checkpoint-" + kind
        capture.lifetime = .keepAlways
        add(capture)
    }

    func testAbandonRelaunchCancelAndConfirmDeletion() throws {
        try launch()
        start()
        XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 6))
        tap(app.buttons["higher"])
        XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 6))
        tap(app.buttons["end-round"])
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        app.terminate()
        try launch()
        history()
        let filters = app.buttons["history-filters"]
        let status = app.descendants(matching: .any)["history-status-filter"].firstMatch
        let checkpoint = app.descendants(matching: .any)["attempt-abandoned"].firstMatch
        tap(filters)
        tap(status)
        tap(app.buttons[pad ? "Completed" : "已完成"].firstMatch)
        tap(filters, back: true)
        XCTAssertTrue(app.staticTexts["history-no-filter-matches"].waitForExistence(timeout: 5))
        XCTAssertFalse(checkpoint.exists)
        tap(filters)
        tap(status)
        tap(app.buttons[pad ? "Abandoned round" : "本轮提前结束"].firstMatch)
        tap(filters, back: true)
        XCTAssertTrue(checkpoint.waitForExistence(timeout: 5))
        XCTAssertTrue(checkpoint.label.contains(pad ? "Unanswered" : "未作答"))
        XCTAssertFalse(app.buttons["attempt-delete"].exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        let capture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        capture.name = "FilterCheckpoint"
        capture.lifetime = .keepAlways
        add(capture)
        tap(app.buttons["history-filter-reset"], back: true)
        progress("abandoned", name: pad ? "Abandoned round" : "本轮提前结束")
        tap(app.buttons["attempt-delete"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "Cancel" : "取消"].firstMatch.tap()
        tap(app.buttons["attempt-delete"])
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "Delete checkpoint" : "删除进度记录"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts[pad ? "No sessions yet" : "还没有训练记录"].waitForExistence(timeout: 5))
        app.terminate()
        try launch()
        history()
        XCTAssertTrue(app.staticTexts[pad ? "No sessions yet" : "还没有训练记录"].waitForExistence(timeout: 5))
    }

    func testEarlyPlaybackCancellationAndOneRoundConsent() throws {
        try launch(holding: true)
        start()
        XCTAssertTrue(app.staticTexts["playing-pair"].waitForExistence(timeout: 6))
        tap(app.buttons["end-round"])
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        tap(app.buttons["reset-round"])
        let option = app.switches["keep-attempt"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        XCTAssertEqual(option.value as? String, "0")
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        XCTAssertTrue(option.waitForNonExistence(timeout: 4))
        history()
        progress("invalid", name: pad ? "Invalid round" : "本轮无效")
    }

    func testRelaunchRecoversOnlyCountsWithoutResuming() throws {
        try launch(holding: true)
        start()
        XCTAssertTrue(app.staticTexts["playing-pair"].waitForExistence(timeout: 6))
        app.terminate()
        try launch()
        history()
        progress("incomplete", name: pad ? "Incomplete round" : "本轮未完成")
        XCTAssertFalse(app.buttons["pause-resume"].exists)
        XCTAssertFalse(app.staticTexts["playing-pair"].exists)
    }

    func testDefaultOffDoesNotRecoverAnAbortedPractice() throws {
        try launch(holding: true)
        tap(app.buttons["home-direction"])
        let option = app.switches["keep-attempt"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5))
        XCTAssertEqual(option.value as? String, "0")
        tap(app.buttons["start-round"])
        XCTAssertTrue(app.staticTexts["playing-pair"].waitForExistence(timeout: 6))
        tap(app.buttons["end-round"])
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        app.terminate()
        try launch()
        history()
        XCTAssertTrue(app.staticTexts[pad ? "No sessions yet" : "还没有训练记录"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["attempt-delete"].exists)
    }

    func testCompletionReplacesProgressWithOnlyTheScore() throws {
        try launch()
        start()
        for index in 1...10 {
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 6))
            tap(app.buttons["higher"])
            if index < 10 { tap(app.buttons["next-pair"]) }
        }
        XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 6))
        app.terminate()
        try launch()
        history()
        XCTAssertTrue(app.descendants(matching: .any)["history-practice"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["attempt-delete"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["attempt-incomplete"].firstMatch.exists)
    }
}
#endif
