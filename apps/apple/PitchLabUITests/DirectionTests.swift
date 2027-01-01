import XCTest

@MainActor
final class DirectionTests: XCTestCase {
    private enum LaunchError: Error { case silentOutputUnavailable }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Direction\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch(_ language: String, silent: Bool) throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", language]
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        if silent { app.launchArguments.append("--pitchlab-silent-direction=" + session) }
        app.launch()
        if silent {
            let marker = app.staticTexts["silent-direction-" + session]
            guard marker.waitForExistence(timeout: 10) else {
                app.terminate()
                throw LaunchError.silentOutputUnavailable
            }
        }
        XCTAssertTrue(app.buttons["home-direction"].waitForExistence(timeout: 10))
        return app
    }

    private func history(_ app: XCUIApplication, label: String = "History") {
        let button = primaryTab(app, "history")
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    private func enableAnswers(_ app: XCUIApplication) {
        let option = app.switches["keep-answers"].firstMatch
        let control = option.switches.firstMatch
        for _ in 0..<8 where !control.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(control.isHittable)
        XCTAssertEqual(option.value as? String, "0")
        control.tap()
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1'"), object: option)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        revealStart(app)
    }

    private func revealStart(_ app: XCUIApplication) {
        let start = app.buttons["start-round"]
        for _ in 0..<10 where !start.isHittable || start.frame.maxY > app.frame.maxY - 100 {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(start.isHittable)
    }

    private func startRound(_ app: XCUIApplication) {
        revealStart(app)
        app.buttons["start-round"].tap()
    }

    #if DEBUG && targetEnvironment(simulator)
    func testA2FocusKeepsAnswersStableAndSeparatesAssessment() throws {
        let app = try launch("en", silent: true)
        defer { app.terminate() }
        let home = primaryTab(app, "home")
        let entry = app.buttons["home-direction"]
        entry.tap()
        XCTAssertTrue(app.staticTexts["mode-description"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["setup-volume"].firstMatch.exists)
        let start = app.buttons["start-round"]
        revealStart(app)
        let permission = app.switches["keep-answers"].firstMatch
        if permission.exists {
            XCTAssertLessThan(permission.frame.midY, start.frame.midY)
            XCTAssertEqual(permission.value as? String, "0")
        }
        capture("A2Setup")
        start.tap()
        let awaiting = app.staticTexts["awaiting-answer"]
        XCTAssertTrue(awaiting.waitForExistence(timeout: 10))
        XCTAssertFalse(home.exists, "Global navigation must not compete with an active round.")
        let higher = app.buttons["higher"]
        let lower = app.buttons["lower"]
        XCTAssertTrue(higher.isHittable && lower.isHittable)
        XCTAssertTrue(higher.isEnabled && lower.isEnabled)
        XCTAssertGreaterThanOrEqual(higher.frame.height, 44)
        XCTAssertGreaterThanOrEqual(lower.frame.height, 44)
        let before = [higher.frame, lower.frame]
        capture("A2PracticeAnswer")
        higher.doubleTap()
        let next = app.buttons["next-pair"]
        XCTAssertTrue(next.waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["trial-number"].label, "1 / 10")
        XCTAssertFalse(higher.isEnabled)
        XCTAssertFalse(lower.isEnabled)
        XCTAssertEqual(higher.frame.midY, before[0].midY, accuracy: 8)
        XCTAssertEqual(lower.frame.midY, before[1].midY, accuracy: 8)
        XCTAssertTrue(app.descendants(matching: .any)["direction-feedback"].firstMatch.exists)
        XCTAssertTrue(next.isHittable)
        capture("A2PracticeFeedback")
        let pause = app.buttons["pause-practice"]
        for _ in 0..<5 where !pause.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(pause.isHittable)
        pause.tap()
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(next.isHittable)
        XCTAssertFalse(home.exists)
        app.buttons["end-round"].tap()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        app.buttons["reset-round"].tap()
        let mode = app.segmentedControls.buttons["Assessment"]
        for _ in 0..<8 where !mode.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(mode.isHittable)
        mode.tap()
        startRound(app)
        XCTAssertTrue(awaiting.waitForExistence(timeout: 10))
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].firstMatch.exists)
        let assessmentBefore = [higher.frame, lower.frame]
        capture("A2AssessmentAnswer")
        lower.doubleTap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(higher.isEnabled)
        XCTAssertFalse(lower.isEnabled)
        XCTAssertEqual(app.staticTexts["trial-number"].label, "1 / 20")
        XCTAssertEqual(higher.frame.midY, assessmentBefore[0].midY, accuracy: 8)
        XCTAssertEqual(lower.frame.midY, assessmentBefore[1].midY, accuracy: 8)
        XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertFalse(app.buttons["pause-practice"].exists)
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        capture("A2AssessmentSubmitted")
        app.buttons["end-round"].tap()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertTrue(home.waitForExistence(timeout: 5))
    }

    func testA2IPadRotationRetainsActiveFocusAndAnswer() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation only")
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = try launch("en", silent: true)
        defer { app.terminate() }
        let home = primaryTab(app, "home")
        app.buttons["home-direction"].tap()
        startRound(app)
        let awaiting = app.staticTexts["awaiting-answer"]
        let answer = app.buttons["higher"]
        let next = app.buttons["next-pair"]
        let trial = app.staticTexts["trial-number"]
        XCTAssertTrue(awaiting.waitForExistence(timeout: 10))
        XCTAssertFalse(home.exists)
        XCTAssertEqual(trial.label, "1 / 10")
        XCTAssertTrue(answer.isHittable)
        capture("A2PadLandscapeFocus")
        func rotate(_ orientation: UIDeviceOrientation, portrait: Bool, control: XCUIElement) {
            XCUIDevice.shared.orientation = orientation
            let ready = NSPredicate { _, _ in
                (portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height)
                    && control.isHittable
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: ready, object: nil)], timeout: 8), .completed)
            // Wait for the system's rotation presentation to settle before
            // inspecting geometry or capturing a visual artifact.
            var last = control.frame
            for _ in 0..<8 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
                let now = control.frame
                if now == last { break }
                last = now
            }
        }
        rotate(.portrait, portrait: true, control: answer)
        XCTAssertTrue(awaiting.exists)
        XCTAssertEqual(trial.label, "1 / 10")
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.buttons["stop-pair"].exists)
        capture("A2PadPortraitFocus")
        answer.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertFalse(answer.isEnabled)
        rotate(.landscapeLeft, portrait: false, control: next)
        XCTAssertTrue(app.staticTexts["submitted"].exists)
        XCTAssertEqual(trial.label, "1 / 10")
        XCTAssertFalse(home.exists)
        XCTAssertFalse(answer.isEnabled)
        capture("A2PadLandscapeFeedback")
        app.buttons["end-round"].tap()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertTrue(home.waitForExistence(timeout: 5))
    }

    func testA2LargestTextChineseDarkCanStopAndExit() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchArguments = ["-language", "zh-Hans", "-appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                               "--pitchlab-silent-direction=" + id, "--pitchlab-wait-for-stop=" + id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 10))
        let entry = app.buttons["home-direction"]
        for _ in 0..<10 where !entry.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        let start = app.buttons["start-round"]
        for _ in 0..<30 where !start.isHittable || start.frame.maxY > app.frame.maxY - 100 {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(start.isHittable)
        capture("A2MaxTextSetup")
        start.tap()
        XCTAssertTrue(app.staticTexts["playing-pair"].waitForExistence(timeout: 8))
        XCTAssertFalse(primaryTab(app, "home").exists)
        XCTAssertFalse(app.buttons["higher"].isEnabled)
        let stop = app.buttons["stop-pair"]
        for _ in 0..<15 where !stop.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(stop.isHittable)
        XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
        capture("A2MaxTextStop")
        stop.tap()
        XCTAssertTrue(app.staticTexts["pair-interrupted"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["higher"].isEnabled)
        XCTAssertTrue(app.buttons["replay-pair"].exists)
        let end = app.buttons["end-round"]
        for _ in 0..<10 where !end.isHittable {
            if end.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(end.isHittable)
        XCTAssertGreaterThanOrEqual(end.frame.height, 44)
        end.tap()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertTrue(primaryTab(app, "home").waitForExistence(timeout: 5))
        capture("A2MaxTextEnded")
    }

    /// Fixture: a disposable simulator root containing a non-directory
    /// device path. This is an actual storage failure, not a mock score.
    func testA2FailedScoreSaveIsNotReportedSaved() throws {
        continueAfterFailure = false
        let fixture = ProcessInfo.processInfo.environment["PITCHLAB_A2_FAILURE_FIXTURE_ID"]
        try XCTSkipUnless(fixture != nil, "Requires an isolated blocked-device fixture")
        let id = try XCTUnwrap(fixture)
        _ = try XCTUnwrap(UUID(uuidString: id))
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchArguments = ["-language", "en", "-appearance", "light", "--pitchlab-silent-direction=" + id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 10))
        app.buttons["home-direction"].tap()
        startRound(app)
        for index in 1...10 {
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
            app.buttons["higher"].tap()
            if index < 10 { app.buttons["next-pair"].tap() }
        }
        XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["history-save-error"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["history-save-success"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["answers-saved"].exists)
        capture("A2SaveFailed")
        primaryTab(app, "history").tap()
        XCTAssertFalse(app.descendants(matching: .any)["history-practice"].firstMatch.exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
    }

    func testSilentAnswerPermissionIsSeparateAndResets() throws {
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let app = try launch(pad ? "en" : "zh-Hans", silent: true)
        let home = app.buttons["home-direction"]
        for _ in 0..<6 where !home.isHittable { app.swipeUp(velocity: .slow) }
        home.tap()
        enableAnswers(app)
        XCTAssertEqual(app.switches["keep-attempt"].firstMatch.value as? String, "0")
        let assessment = app.segmentedControls.buttons.element(boundBy: 1)
        for _ in 0..<8 where !assessment.isHittable { app.swipeDown(velocity: .slow) }
        assessment.tap()
        XCTAssertTrue(app.switches["keep-assessment"].firstMatch.waitForExistence(timeout: 5))
        enableAnswers(app)
        XCTAssertEqual(app.switches["keep-assessment"].firstMatch.value as? String, "0")
        capture("IndependentConsent")
        XCUIDevice.shared.press(.home)
        app.activate()
        let option = app.switches["keep-answers"].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 6))
        XCTAssertEqual(option.value as? String, "0")
    }

    func testSilentAssessmentAnswersOnlyAfterCompletion() throws {
        try assessmentSummaryWithoutIndividualAnswers(silent: true, retain: true)
    }

    func testSilentPracticeReplayAndSummary() throws { try practiceReplayAndSummary(silent: true) }
    func testSilentInterruptedPracticeKeepsOnlyScore() throws {
        try practiceReplayAndSummary(silent: true, interrupt: true)
    }

    func testSilentPracticeReplayAndSummaryEnglish() throws {
        try practiceReplayAndSummary(silent: true, language: "en")
    }
    func testSilentPairOfPracticesHasNoPlaybackComparison() throws {
        let app = try launch("en", silent: true)
        defer { app.terminate() }
        let session = try XCTUnwrap(app.launchEnvironment["PITCHLAB_TEST_HISTORY"])
        app.buttons["home-direction"].tap()
        for round in 1...2 {
            XCTAssertTrue(app.buttons["start-round"].waitForExistence(timeout: 5))
            enableAnswers(app)
            startRound(app)
            for index in 1...10 {
                XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
                app.buttons["higher"].tap()
                if index < 10 { app.buttons["next-pair"].tap() }
            }
            XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["correct-count"].label, "5 / 10")
            XCTAssertTrue(app.staticTexts["answers-saved"].exists)
            if round == 1 { app.buttons["reset-round"].tap() }
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10))
        let score = app.staticTexts["practice-goal-score"]
        for _ in 0..<5 where !score.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(score.isHittable)
        XCTAssertFalse(app.staticTexts["practice-goal-previous"].waitForExistence(timeout: 2))
        XCTAssertFalse(app.staticTexts["practice-goal-suggestion"].exists)
        history(app)
        XCTAssertTrue(app.buttons["history-export-csv"].waitForExistence(timeout: 5))
        let rows = app.descendants(matching: .any).matching(identifier: "history-practice")
        let second = rows.element(boundBy: 1)
        for _ in 0..<5 where !second.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(second.waitForExistence(timeout: 5))
    }

    func testCancelThenClearOnlySavedLocalPracticeDetails() throws {
        let app = try launch("en", silent: true)
        app.buttons["home-direction"].tap()
        enableAnswers(app)
        startRound(app)
        for index in 1...10 {
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
            app.buttons["higher"].tap()
            if index < 10 { app.buttons["next-pair"].tap() }
        }
        XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["correct-count"].label, "5 / 10")
        let clear = app.buttons["clear-training"]
        func settings() {
            let tab = primaryTab(app, "settings")
            tab.tap()
            openDataPrivacy(app)
            for _ in 0..<8 where !clear.isHittable { app.swipeUp() }
            XCTAssertTrue(clear.isHittable)
        }

        func openHistoryDetail() {
            history(app)
            let row = app.descendants(matching: .any)["history-practice"].firstMatch
            if row.isHittable {
                XCTAssertTrue(row.label.contains("5 / 10"))
                row.tap()
            }
            assertRoundTitle(app, expected: "Round details")
        }

        func preview() {
            let select = app.buttons["clear-device-practice-answers"]
            if !select.exists {
                settings()
                clear.tap()
            }
            XCTAssertTrue(select.waitForExistence(timeout: 5))
            select.tap()
            XCTAssertTrue(app.staticTexts["clear-selection"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["clear-count-scores"].label, "0")
            XCTAssertEqual(app.staticTexts["clear-count-answers"].label, "1")
            XCTAssertEqual(app.staticTexts["clear-count-trials"].label, "10")
            XCTAssertTrue(app.staticTexts.containing(NSPredicate(
                format: "label CONTAINS %@", "Saved answers and playback conditions"
            )).firstMatch.exists)
        }

        preview()
        let cancel = app.buttons["clear-cancel"]
        for _ in 0..<4 where !cancel.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        XCTAssertTrue(app.buttons["clear-device-practice-answers"].waitForExistence(timeout: 5))
        openHistoryDetail()
        let trial = app.descendants(matching: .any)["history-detail-local-trial-1"].firstMatch
        for _ in 0..<3 where !trial.exists { app.swipeUp() }
        XCTAssertTrue(trial.exists)

        (primaryTab(app, "settings")).tap()
        preview()
        let confirm = app.buttons["clear-confirm"]
        for _ in 0..<4 where !confirm.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        let status = app.staticTexts["clear-result"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Selected local data cleared.")

        openHistoryDetail()
        XCTAssertTrue(app.staticTexts["history-detail-summary-only"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["history-detail-score"].firstMatch.exists)
        XCTAssertFalse(trial.exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-mean-time"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-median-time"].exists)
    }
    func testSilentAssessmentEarlyExitAndInterruption() throws { try assessmentEarlyExitAndInterruption(silent: true) }
    func testSilentAssessmentSummaryWithoutIndividualAnswers() throws { try assessmentSummaryWithoutIndividualAnswers(silent: true) }
    #endif

    func testPracticeReplayAndSummary() throws { try practiceReplayAndSummary(silent: false) }

    private func practiceReplayAndSummary(silent: Bool, language: String = "zh-Hans", interrupt: Bool = false) throws {
        let english = language == "en"
        let app = try launch(language, silent: silent)
        let training = primaryTab(app, "training")
        training.tap()
        XCTAssertTrue(app.buttons["direction"].waitForExistence(timeout: 5))
        app.buttons["direction"].tap()
        XCTAssertTrue(app.buttons["interval-700"].waitForExistence(timeout: 5))
        app.buttons["interval-700"].tap()
        enableAnswers(app)
        capture("Setup")
        startRound(app)

        let ready = app.staticTexts["awaiting-answer"]
        for index in 1...10 {
            XCTAssertTrue(ready.waitForExistence(timeout: 10))
            XCTAssertEqual(app.staticTexts["trial-number"].label, "\(index) / 10")
            if index == 1 {
                capture("Answer")
                if interrupt {
                    XCUIDevice.shared.press(.home)
                    app.activate()
                    XCTAssertTrue(app.staticTexts["pair-interrupted"].waitForExistence(timeout: 5))
                    XCTAssertFalse(app.buttons["higher"].isEnabled)
                    capture("Interrupted")
                }
                for _ in 0..<2 {
                    app.buttons["replay-pair"].tap()
                    XCTAssertTrue(ready.waitForExistence(timeout: 10))
                    XCTAssertEqual(app.staticTexts["trial-number"].label, "1 / 10")
                }
            }
            app.buttons["higher"].tap()
            if index < 10 {
                XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 5))
                if index == 1 {
                    let feedback = app.descendants(matching: .any)["direction-feedback"].firstMatch
                    XCTAssertTrue(feedback.label.contains("700"))
                    XCTAssertFalse(app.staticTexts["practice-hum"].exists)
                    XCTAssertFalse(app.staticTexts["practice-last-pair"].exists)
                    capture("Feedback")
                }
                app.buttons["next-pair"].tap()
            }
        }
        let score = app.staticTexts["correct-count"]
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertEqual(score.label, "5 / 10")
        XCTAssertTrue(app.descendants(matching: .any)["history-save-success"].firstMatch.exists)
        let heading = app.staticTexts["practice-complete"]
        let last = app.staticTexts["practice-last-pair"]
        let verdict = app.descendants(matching: .any)["direction-feedback"].firstMatch
        let cue = app.staticTexts["practice-hum"]
        XCTAssertTrue(heading.isHittable)
        XCTAssertEqual(heading.label, english ? "Practice complete" : "练习已完成")
        XCTAssertEqual(last.label, english ? "Last pair" : "最后一题")
        XCTAssertLessThan(heading.frame.midY, score.frame.midY)
        XCTAssertLessThan(score.frame.midY, last.frame.midY)
        XCTAssertLessThan(last.frame.midY, verdict.frame.midY)
        XCTAssertLessThan(verdict.frame.midY, cue.frame.midY)
        let higher = verdict.label.contains(english ? "The second tone was higher." : "第二个音更高。")
        let lower = verdict.label.contains(english ? "The second tone was lower." : "第二个音更低。")
        XCTAssertNotEqual(higher, lower)
        let motion = english ? (higher ? "hum upward" : "hum downward") : (higher ? "往上哼" : "往下哼")
        XCTAssertTrue(cue.label.contains(motion))
        XCTAssertTrue(cue.label.contains(english ? "stop if uncomfortable" : "不舒服就停下"))
        let retryRows = app.descendants(matching: .any).matching(identifier: "practice-retried-pairs")
        XCTAssertEqual(retryRows.count, 1)
        let retried = retryRows.firstMatch
        XCTAssertEqual(retried.label, english ? "Pairs retried" : "重试题数")
        XCTAssertEqual(retried.value as? String, "1")
        let mean = app.descendants(matching: .any)["practice-mean-time"].firstMatch
        let median = app.descendants(matching: .any)["practice-median-time"].firstMatch
        XCTAssertEqual(mean.label, english ? "Average response time" : "平均作答时间")
        XCTAssertEqual(median.label, english ? "Median response time" : "作答时间中位数")
        var displayed: [String] = []
        for metric in [mean, median] {
            let value = try XCTUnwrap(metric.value as? String)
            displayed.append(value)
            XCTAssertTrue(value.hasSuffix(" ms"))
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(Int(value.dropLast(3))), 0)
        }
        XCTAssertLessThan(mean.frame.midY, median.frame.midY)
        XCTAssertLessThan(median.frame.midY, retried.frame.midY)
        let timing = app.staticTexts[english
            ? "Each response is timed from the end of the last playback of that pair."
            : "每题从最后一次播放结束时开始计时。"]
        XCTAssertTrue(timing.waitForExistence(timeout: 5))
        XCTAssertLessThan(retried.frame.midY, timing.frame.midY)
        XCTAssertTrue(app.staticTexts[interrupt ? "answers-unavailable" : "answers-saved"].exists)
        capture("Summary")
        for _ in 0..<5 where !cue.isHittable { app.swipeUp() }
        XCTAssertTrue(cue.isHittable)
        capture("LastPair")
        let review = app.buttons["practice-trial-review"]
        XCTAssertTrue(review.exists)
        let firstTrial = app.descendants(matching: .any)["practice-review-trial-1"].firstMatch
        XCTAssertFalse(firstTrial.exists)
        for _ in 0..<3 where !review.isHittable { app.swipeUp() }
        review.tap()
        XCTAssertTrue(firstTrial.waitForExistence(timeout: 5))
        XCTAssertTrue(firstTrial.label.contains("700"))
        XCTAssertTrue(app.staticTexts["practice-trial-disclosure"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["practice-review-trial-10"].firstMatch.exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-review-trial-11"].firstMatch.exists)
        review.tap()
        XCTAssertFalse(firstTrial.exists)
        let reset = app.buttons["reset-round"]
        for _ in 0..<8 where !reset.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(reset.isHittable)
        reset.tap()
        XCTAssertTrue(app.buttons["start-round"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        if silent {
            let session = try XCTUnwrap(app.launchEnvironment["PITCHLAB_TEST_HISTORY"])
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                XCTFail("Expected the same synthetic history on relaunch.")
                return
            }
            let latest = app.staticTexts["practice-goal-score"]
            let verdict = app.staticTexts["practice-goal-verdict"]
            for _ in 0..<5 where !verdict.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(verdict.isHittable)
            let expectedScore = english ? "700 cents · 5 of 10 correct" : "700 音分 · 共 10 题，答对 5 题"
            XCTAssertEqual(latest.label, expectedScore)
            XCTAssertEqual(verdict.label, english ? "This round is below your current goal." : "这一轮未达到当前目标。")
            XCTAssertFalse(app.staticTexts["practice-goal-aim"].exists)
            XCTAssertFalse(app.staticTexts["practice-goal-previous"].exists)
            XCTAssertFalse(app.staticTexts["practice-goal-suggestion"].exists)
            capture("HomeGoal")
            let recent = app.descendants(matching: .any)["recent-session"].firstMatch
            for _ in 0..<8 where !recent.isHittable {
                if recent.exists && recent.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(recent.isHittable)
            XCTAssertTrue(recent.label.contains(english ? "Pitch Direction · Practice" : "音高辨别 · 练习"))
            XCTAssertEqual(app.staticTexts["recent-count"].label, english ? "Saved sessions · 1" : "已保存 1 次训练")
            XCTAssertTrue(recent.label.contains(expectedScore))
            XCTAssertFalse(app.descendants(matching: .any)["recent-assessment"].firstMatch.exists)
            capture("RecentTraining")
        }
        history(app, label: english ? "History" : "记录")
        let row = app.descendants(matching: .any)["history-practice"].firstMatch
        XCTAssertTrue(app.buttons["history-export-csv"].waitForExistence(timeout: 5))
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("700"))
        XCTAssertTrue(row.label.contains("5 / 10"))
        capture("HistoryPractice")
        row.tap()
        XCTAssertTrue(app.descendants(matching: .any)["history-detail-score"].firstMatch.waitForExistence(timeout: 5))
        assertRoundTitle(app, expected: english ? "Round details" : "训练详情")
        capture("HistoryTitle")
        if !interrupt {
            for (index, metric) in [mean, median].enumerated() {
                for _ in 0..<2 where !metric.exists { app.swipeUp() }
                XCTAssertTrue(metric.waitForExistence(timeout: 5))
                XCTAssertEqual(metric.value as? String, displayed[index])
            }
            capture("HistoryTiming")
            let localTrial = app.descendants(matching: .any)["history-detail-local-trial-1"].firstMatch
            for _ in 0..<3 where !localTrial.exists { app.swipeUp() }
            XCTAssertTrue(localTrial.waitForExistence(timeout: 5))
            XCTAssertTrue(localTrial.label.contains("700"))
            XCTAssertFalse(app.staticTexts["history-detail-summary-only"].exists)
        } else {
            XCTAssertTrue(app.staticTexts["history-detail-summary-only"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.descendants(matching: .any)["history-detail-local-trial-1"].firstMatch.exists)
            XCTAssertFalse(mean.exists)
            XCTAssertFalse(median.exists)
        }
        XCTAssertFalse(app.descendants(matching: .any)["history-detail-trial-1"].firstMatch.exists)
        app.navigationBars.firstMatch.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        if english {
            let disclosure = app.buttons["history-filters"]
            XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
            disclosure.tap()
            let filter = app.descendants(matching: .any)["history-mode-filter"].firstMatch
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            filter.tap()
            app.buttons["Assessment"].firstMatch.tap()
            // At accessibility sizes the expanded filter panel can occupy
            // the entire lazy List. Collapse it without changing the filter.
            XCTAssertTrue(app.buttons["history-filter-reset"].waitForExistence(timeout: 5))
            disclosure.tap()
            XCTAssertTrue(app.staticTexts["history-no-filter-matches"].waitForExistence(timeout: 5))
            XCTAssertFalse(row.exists)
            app.buttons["history-filter-reset"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            for id in ["history-export-csv", "history-export-markdown", "history-export-json"] {
                if id == "history-export-markdown" {
                    for _ in 0..<4 where !disclosure.exists || !disclosure.isHittable { app.swipeDown() }
                    XCTAssertTrue(disclosure.isHittable)
                    disclosure.tap()
                    XCTAssertTrue(filter.waitForExistence(timeout: 5))
                    XCTAssertTrue(filter.isHittable)
                    filter.tap()
                    app.buttons["Practice"].firstMatch.tap()
                    XCTAssertTrue(app.buttons["history-filter-reset"].waitForExistence(timeout: 5))
                    disclosure.tap()
                    XCTAssertTrue(row.waitForExistence(timeout: 5))
                }
                let export = app.buttons[id]
                for _ in 0..<3 where !export.isHittable { app.swipeUp() }
                if id != "history-export-csv" {
                    XCTAssertTrue(export.label.contains("filtered"))
                }
                export.tap()
                let save = app.descendants(matching: .any).matching(NSPredicate(
                    format: "identifier == %@ OR (elementType == %d AND label == %@)",
                    "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, "Save"
                )).firstMatch
                XCTAssertTrue(save.waitForExistence(timeout: 10))
                let cancel = try XCTUnwrap(app.buttons.matching(identifier: "Cancel").allElementsBoundByIndex
                    .first(where: { $0.isHittable && $0.frame.width >= 24 }))
                cancel.tap()
                XCTAssertTrue(save.waitForNonExistence(timeout: 5))
                XCTAssertTrue(row.waitForExistence(timeout: 5))
                XCTAssertTrue(row.label.contains("5 / 10"))
            }
        }
    }

    func testAssessmentEarlyExitAndInterruption() throws { try assessmentEarlyExitAndInterruption(silent: false) }

    private func assessmentEarlyExitAndInterruption(silent: Bool) throws {
        let app = try launch("en", silent: silent)
        app.buttons["home-direction"].tap()
        let assessment = app.segmentedControls.buttons.element(boundBy: 1)
        XCTAssertTrue(assessment.waitForExistence(timeout: 5))
        assessment.tap()
        XCTAssertTrue(app.staticTexts["mode-description"].label.contains("20 pairs"))
        capture("Assessment")
        startRound(app)
        XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        app.buttons["lower"].tap()
        XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].exists)
        app.buttons["end-round"].tap()
        XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["round-status"].label, "Abandoned round")
        XCTAssertEqual(app.staticTexts["round-validity"].label, "Valid pairs: 1 · Invalid pairs: 0")
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertFalse(app.staticTexts["practice-hum"].exists)
        XCTAssertFalse(app.buttons["practice-trial-review"].exists)

        if silent {
            app.buttons["reset-round"].tap()
            startRound(app)
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
            app.buttons["higher"].tap()
            XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 5))
            XCUIDevice.shared.press(.home)
            app.activate()
            XCTAssertTrue(app.staticTexts["round-ended"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["round-status"].label, "Abandoned round")
            XCTAssertEqual(app.staticTexts["round-validity"].label, "Valid pairs: 1 · Invalid pairs: 0")
            XCTAssertFalse(app.buttons["next-pair"].exists)
            XCTAssertFalse(app.staticTexts["correct-count"].exists)
            XCTAssertFalse(app.staticTexts["practice-hum"].exists)
        }

        app.buttons["reset-round"].tap()
        startRound(app)
        XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
        XCUIDevice.shared.press(.home)
        app.activate()
        let ended = app.staticTexts["round-ended"]
        XCTAssertTrue(ended.waitForExistence(timeout: 5))
        XCTAssertEqual(ended.label, "Assessment interrupted")
        XCTAssertEqual(app.staticTexts["round-status"].label, "Abandoned round")
        XCTAssertEqual(app.staticTexts["round-validity"].label, "Valid pairs: 0 · Invalid pairs: 1")
        XCTAssertFalse(app.buttons["replay-pair"].exists)
        XCTAssertFalse(app.staticTexts["correct-count"].exists)
        XCTAssertFalse(app.staticTexts["practice-hum"].exists)
        history(app)
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 5))
        capture("HistoryAfterInterrupt")
    }

    func testAssessmentSummaryWithoutIndividualAnswers() throws { try assessmentSummaryWithoutIndividualAnswers(silent: false) }

    private func assessmentSummaryWithoutIndividualAnswers(silent: Bool, retain: Bool = false) throws {
        let app = try launch("en", silent: silent)
        app.buttons["home-direction"].tap()
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        if retain { enableAnswers(app) }
        else { XCTAssertEqual(app.switches["keep-answers"].firstMatch.value as? String, "0") }
        startRound(app)
        for index in 1...20 {
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
            app.buttons["lower"].tap()
            if index < 20 {
                XCTAssertTrue(app.buttons["next-pair"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].exists)
                app.buttons["next-pair"].tap()
            }
        }
        let score = app.staticTexts["correct-count"]
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertEqual(score.label, "10 / 20")
        XCTAssertFalse(app.descendants(matching: .any)["direction-feedback"].exists)
        XCTAssertFalse(app.staticTexts["practice-hum"].exists)
        XCTAssertFalse(app.staticTexts["practice-last-pair"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-median-time"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-retried-pairs"].exists)
        XCTAssertFalse(app.buttons["practice-trial-review"].exists)
        XCTAssertEqual(app.staticTexts["answers-saved"].exists, retain)
        capture("AssessmentSummary")
        if retain {
            let session = try XCTUnwrap(app.launchEnvironment["PITCHLAB_TEST_HISTORY"])
            app.terminate()
            app.launch()
            XCTAssertTrue(app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10))
        }
        history(app)
        let row = app.descendants(matching: .any)["history-assessment"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("1200"))
        XCTAssertTrue(row.label.contains("10 / 20"))
        capture("HistoryAssessment")
        if silent {
            let panel = app.buttons["fixed-evidence"].firstMatch
            for _ in 0..<6 where !panel.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(panel.wait(for: \.isHittable, toEqual: true, timeout: 6))
            panel.tap()
            XCTAssertTrue(app.staticTexts["fixed-empty"].waitForExistence(timeout: 5))
            XCTAssertFalse(app.descendants(matching: .any)["fixed-group"].firstMatch.exists)
            panel.tap()
            for _ in 0..<6 where !row.isHittable { app.swipeDown(velocity: .slow) }
            XCTAssertTrue(row.wait(for: \.isHittable, toEqual: true, timeout: 5))
        }
        row.tap()
        let first = app.descendants(matching: .any)["history-detail-local-trial-1"].firstMatch
        if retain {
            for _ in 0..<4 where !first.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(first.isHittable)
            capture("SavedAssessment")
            // The localized signed interval uses thousands grouping.
            let label = first.label.replacingOccurrences(of: "−", with: "-")
            XCTAssertTrue(label.contains("Your answer: Lower"), label)
            let higher = label.contains("Expected answer: Higher")
            XCTAssertTrue(higher || label.contains("Expected answer: Lower"), label)
            XCTAssertTrue(label.contains(higher ? "+1,200" : "-1,200"), label)
            let last = app.descendants(matching: .any)["history-detail-local-trial-20"].firstMatch
            for _ in 0..<16 where !last.isHittable { app.swipeUp() }
            XCTAssertTrue(last.isHittable)
            XCTAssertTrue(last.label.contains("Your answer: Lower"), last.label)
            capture("SavedAssessmentEnd")
            XCTAssertFalse(app.descendants(matching: .any)["history-detail-local-trial-21"].firstMatch.exists)
        } else {
            XCTAssertTrue(app.staticTexts["history-detail-summary-only"].waitForExistence(timeout: 5))
            XCTAssertFalse(first.exists)
        }
        if silent {
            let session = try XCTUnwrap(app.launchEnvironment["PITCHLAB_TEST_HISTORY"])
            app.terminate()
            app.launch()
            XCTAssertTrue(app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10))
            let latest = app.descendants(matching: .any)["recent-assessment"].firstMatch
            for _ in 0..<5 where !latest.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(latest.isHittable)
            XCTAssertTrue(latest.label.contains("Latest assessment"))
            XCTAssertTrue(latest.label.contains("Pitch Direction · Assessment"))
            XCTAssertTrue(latest.label.contains("10 of 20 correct"))
            XCTAssertFalse(app.descendants(matching: .any)["recent-session"].firstMatch.exists)
            capture("RecentAssessment")
        }
    }
}
