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
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let button = pad ? app.descendants(matching: .any)["history"].firstMatch : app.tabBars.buttons[label]
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
    }

    #if DEBUG && targetEnvironment(simulator)
    func testSilentPracticeReplayAndSummary() throws { try practiceReplayAndSummary(silent: true) }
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
            app.buttons["start-round"].tap()
            for index in 1...10 {
                XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
                app.buttons["higher"].tap()
                if index < 10 { app.buttons["next-pair"].tap() }
            }
            XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.staticTexts["correct-count"].label, "5 / 10")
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
        app.buttons["start-round"].tap()
        for index in 1...10 {
            XCTAssertTrue(app.staticTexts["awaiting-answer"].waitForExistence(timeout: 10))
            app.buttons["higher"].tap()
            if index < 10 { app.buttons["next-pair"].tap() }
        }
        XCTAssertTrue(app.staticTexts["correct-count"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["correct-count"].label, "5 / 10")
        let clear = app.buttons["clear-local-practice-details"]
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func settings() {
            let tab = pad ? app.buttons["settings"] : app.tabBars.buttons["Settings"]
            tab.tap()
            for _ in 0..<5 where !clear.isHittable { app.swipeUp() }
            XCTAssertTrue(clear.isHittable)
        }

        func openHistoryDetail() {
            history(app)
            let row = app.descendants(matching: .any)["history-practice"].firstMatch
            if row.isHittable {
                XCTAssertTrue(row.label.contains("5 / 10"))
                row.tap()
            }
            XCTAssertTrue(app.navigationBars["Round details"].waitForExistence(timeout: 5))
        }

        settings()
        clear.tap()
        var confirmation = app.alerts["Clear local practice details?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@", "saved answers and playback conditions"
        )).firstMatch.exists)
        confirmation.buttons["Cancel"].tap()
        openHistoryDetail()
        let trial = app.descendants(matching: .any)["history-detail-local-trial-1"].firstMatch
        for _ in 0..<3 where !trial.exists { app.swipeUp() }
        XCTAssertTrue(trial.exists)

        settings()
        clear.tap()
        confirmation = app.alerts["Clear local practice details?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        // iOS 27 exposes both the alert's SwiftUI host and native button.
        let confirm = confirmation.buttons.matching(identifier: "confirm-clear-practice-details").firstMatch
        XCTAssertTrue(confirm.isHittable)
        confirm.tap()
        let status = app.staticTexts["clear-practice-details-status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Local practice details cleared. Your scores are unchanged.")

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

    private func practiceReplayAndSummary(silent: Bool, language: String = "zh-Hans") throws {
        let english = language == "en"
        let app = try launch(language, silent: silent)
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let training = pad ? app.descendants(matching: .any)["training"].firstMatch : app.tabBars.buttons[english ? "Training" : "训练"]
        training.tap()
        XCTAssertTrue(app.buttons["direction"].waitForExistence(timeout: 5))
        app.buttons["direction"].tap()
        XCTAssertTrue(app.buttons["interval-700"].waitForExistence(timeout: 5))
        app.buttons["interval-700"].tap()
        capture("Setup")
        app.buttons["start-round"].tap()

        let ready = app.staticTexts["awaiting-answer"]
        for index in 1...10 {
            XCTAssertTrue(ready.waitForExistence(timeout: 10))
            XCTAssertEqual(app.staticTexts["trial-number"].label, "\(index) / 10")
            if index == 1 {
                capture("Answer")
                XCUIDevice.shared.press(.home)
                app.activate()
                XCTAssertTrue(app.staticTexts["pair-interrupted"].waitForExistence(timeout: 5))
                XCTAssertFalse(app.buttons["higher"].isEnabled)
                capture("Interrupted")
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
                    capture("Feedback")
                }
                app.buttons["next-pair"].tap()
            }
        }
        let score = app.staticTexts["correct-count"]
        XCTAssertTrue(score.waitForExistence(timeout: 5))
        XCTAssertEqual(score.label, "5 / 10")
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
        capture("Summary")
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
        app.buttons["reset-round"].tap()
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
            for _ in 0..<5 where !recent.isHittable { app.swipeUp(velocity: .slow) }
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
        XCTAssertFalse(app.descendants(matching: .any)["history-detail-trial-1"].firstMatch.exists)
        let detail = app.navigationBars[english ? "Round details" : "训练详情"]
        XCTAssertTrue(detail.exists)
        detail.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        if english {
            let disclosure = app.buttons["history-filters"]
            XCTAssertTrue(disclosure.waitForExistence(timeout: 5))
            disclosure.tap()
            let filter = app.descendants(matching: .any)["history-mode-filter"].firstMatch
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            filter.tap()
            app.buttons["Assessment"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["history-no-filter-matches"].waitForExistence(timeout: 5))
            XCTAssertFalse(row.exists)
            app.buttons["history-filter-reset"].tap()
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            for id in ["history-export-csv", "history-export-markdown", "history-export-json"] {
                if id == "history-export-markdown" {
                    // Large text can move the upstream picker out of the lazy
                    // List while reaching the previous export button.
                    for _ in 0..<3 where !filter.exists || !filter.isHittable { app.swipeDown() }
                    XCTAssertTrue(filter.isHittable)
                    filter.tap()
                    app.buttons["Practice"].firstMatch.tap()
                    XCTAssertTrue(row.exists)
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
        app.buttons["start-round"].tap()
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
        XCTAssertFalse(app.buttons["practice-trial-review"].exists)

        if silent {
            app.buttons["reset-round"].tap()
            app.buttons["start-round"].tap()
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
        }

        app.buttons["reset-round"].tap()
        app.buttons["start-round"].tap()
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
        history(app)
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 5))
        capture("HistoryAfterInterrupt")
    }

    func testAssessmentSummaryWithoutIndividualAnswers() throws { try assessmentSummaryWithoutIndividualAnswers(silent: false) }

    private func assessmentSummaryWithoutIndividualAnswers(silent: Bool) throws {
        let app = try launch("en", silent: silent)
        app.buttons["home-direction"].tap()
        app.segmentedControls.buttons.element(boundBy: 1).tap()
        app.buttons["start-round"].tap()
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
        XCTAssertFalse(app.descendants(matching: .any)["practice-median-time"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["practice-retried-pairs"].exists)
        XCTAssertFalse(app.buttons["practice-trial-review"].exists)
        capture("AssessmentSummary")
        history(app)
        let row = app.descendants(matching: .any)["history-assessment"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("1200"))
        XCTAssertTrue(row.label.contains("10 / 20"))
        capture("HistoryAssessment")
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
