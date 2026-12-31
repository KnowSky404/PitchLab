#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class VocalTests: XCTestCase {
    private let app = XCUIApplication()
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func snapshot(_ name: String) {
        let item = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        item.name = "Vocal" + name
        item.lifetime = .keepAlways
        add(item)
    }

    private func open(_ module: String, fixture: String = "tone", chinese: Bool = false,
                      systemAppearance: Bool = false, large: Bool = false) {
        continueAfterFailure = false
        app.launchArguments = ["-language", chinese ? "zh-Hans" : "en"]
        app.launchArguments += ["-appearance", systemAppearance ? "system" : chinese ? "dark" : "light"]
        if large { app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"] }
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = fixture
        app.launch()
        tab("training", chinese ? "训练" : "Training")
        tap("vocal-" + module)
        XCTAssertTrue(app.staticTexts["vocal-synthetic"].waitForExistence(timeout: 6))
    }

    private func tab(_ id: String, _ name: String) {
        let item = primaryTab(app, id)
        XCTAssertTrue(item.waitForExistence(timeout: 10))
        item.tap()
    }

    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        reveal(button)
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        XCTAssertTrue(button.isEnabled, id)
        button.tap()
    }

    private func start() {
        XCTAssertTrue(app.staticTexts["vocal-synthetic"].exists)
        tap("vocal-start")
    }

    private func target() {
        let field = app.textFields["vocal-frequency"]
        reveal(field)
        field.tap()
        field.typeText("440")
        XCTAssertEqual(field.value as? String, "440")
        tap("vocal-done")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 4))
    }

    private func leaveAndReturn() {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 8))
    }

    private func progressConsent(enable: Bool = true) {
        let toggle = app.switches["vocal-keep-progress"].firstMatch
        reveal(toggle)
        XCTAssertEqual(toggle.value as? String, "0")
        guard enable else { return }
        toggle.switches.firstMatch.tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "1"), object: toggle)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: 4), .completed)
    }

    private func reopenHistory(chinese: Bool = false) {
        app.terminate()
        app.launch()
        tab("history", chinese ? "记录" : "History")
    }

    private func checkAttempt(_ status: String, counts: String, title: String) {
        let matches = app.descendants(matching: .any).matching(identifier: "vocal-attempt-" + status)
        let entry = matches.firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 6))
        XCTAssertEqual(matches.count, 1)
        XCTAssertTrue(entry.label.contains(counts), entry.label)
        XCTAssertTrue(entry.label.contains(title), entry.label)
        XCTAssertFalse(entry.label.contains("Hz"))
        // Completed scores precede checkpoints; verify absence at the top.
        for _ in 0..<3 { app.swipeDown(velocity: .slow) }
        XCTAssertFalse(app.buttons["vocal-history"].firstMatch.exists)
        reveal(app.buttons["comparison-files"].firstMatch)
        XCTAssertFalse(app.buttons["vocal-reports"].exists)
        reveal(entry, preferUp: false)
        let delete = app.buttons["vocal-attempt-delete"].firstMatch
        for _ in 0..<6 where !delete.isHittable || delete.frame.maxY > app.frame.maxY - 96 {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(delete.isHittable)
        snapshot("Checkpoint-" + status)
    }

    func testA3VocalFocusStopAndPermissionDenial() {
        open("control", fixture: "trickle")
        let home = primaryTab(app, "home")
        start()
        let stop = app.buttons["vocal-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.isHittable)
        XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        snapshot("A3ControlFocus")
        stop.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["vocal-save"].exists)

        app.terminate()
        open("control", fixture: "deny")
        start()
        XCTAssertTrue(app.staticTexts["Microphone access was denied. You can change it in Settings."].waitForExistence(timeout: 5))
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["vocal-save"].exists)
        snapshot("A3PermissionDenied")
    }

    func testA3LargestTextVocalStop() {
        open("control", fixture: "trickle", chinese: true, large: true)
        let home = primaryTab(app, "home")
        start()
        let stop = app.buttons["vocal-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(stop.label.isEmpty)
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        snapshot("A3LargestTextStop")
        stop.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
    }

    func testA3IPadVocalRotationRetainsFocus() throws {
        try XCTSkipUnless(pad, "iPad rotation only")
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .landscapeLeft
        open("matching")
        tap("vocal-feedback")
        app.buttons["Unassisted assessment"].firstMatch.tap()
        target()
        let home = primaryTab(app, "home")
        start()
        let stop = app.buttons["vocal-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(stop.isHittable)
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.buttons["vocal-replay"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["vocal-live"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        snapshot("A3PadLandscape")
        XCUIDevice.shared.orientation = .portrait
        let orientation = NSPredicate { _, _ in self.app.frame.height > self.app.frame.width && stop.isHittable }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: orientation, object: nil)], timeout: 8), .completed)
        XCTAssertFalse(home.exists)
        XCTAssertFalse(app.buttons["vocal-replay"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["vocal-live"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        snapshot("A3PadPortrait")
        stop.tap()
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["vocal-save"].exists)
    }

    func testHistoryFiltersSeparateCompletedAndAbandonedControl() {
        open("control", chinese: pad)
        progressConsent()
        start()
        XCTAssertTrue(app.buttons["vocal-stop"].waitForExistence(timeout: 5))
        app.buttons["vocal-stop"].tap()
        progressConsent(enable: false)
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        reveal(app.buttons["vocal-save"].firstMatch)
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 6))
        reopenHistory(chinese: pad)

        func topButton(_ id: String) {
            let item = app.buttons[id].firstMatch
            for _ in 0..<6 where !item.isHittable { app.swipeDown(velocity: .slow) }
            XCTAssertTrue(item.isHittable)
            item.tap()
        }
        func choose(_ id: String, _ label: String) {
            topButton("history-filters")
            let picker = app.descendants(matching: .any)[id].firstMatch
            reveal(picker)
            picker.tap()
            let option = app.buttons[label].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
            topButton("history-filters")
        }

        let summary = app.buttons["vocal-history"].firstMatch
        let checkpoint = app.descendants(matching: .any)["vocal-attempt-abandoned"].firstMatch
        choose("history-exercise-filter", pad ? "音高控制" : "Pitch Control")
        reveal(summary)
        reveal(checkpoint)
        XCTAssertTrue(checkpoint.label.contains("0 / 1"))
        XCTAssertFalse(app.buttons["vocal-attempt-delete"].exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        if checkpoint.frame.maxY > app.frame.maxY - 96 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(checkpoint.isHittable)
        snapshot("FilterBoth")
        reveal(app.buttons["comparison-files"].firstMatch)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        choose("history-status-filter", pad ? "已完成" : "Completed")
        reveal(summary)
        summary.tap()
        XCTAssertFalse(checkpoint.exists)
        XCTAssertFalse(app.buttons["vocal-delete"].exists)
        snapshot("FilterCompleted")
        reveal(app.buttons["comparison-files"].firstMatch)
        XCTAssertFalse(app.buttons["vocal-reports"].exists)
        topButton("history-filter-reset")
        reveal(app.buttons["vocal-reports"].firstMatch)
        XCTAssertTrue(app.buttons["vocal-reports"].waitForExistence(timeout: 5))
        reveal(checkpoint, preferUp: false)
        reveal(app.buttons["vocal-attempt-delete"].firstMatch, preferUp: false)
    }

    func testProgressStopNextRoundOffRelaunchAndDelete() {
        open("control", chinese: pad)
        progressConsent()
        start()
        XCTAssertTrue(app.buttons["vocal-stop"].waitForExistence(timeout: 5))
        app.buttons["vocal-stop"].tap()
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        progressConsent(enable: false)
        start()
        XCTAssertTrue(app.buttons["vocal-stop"].waitForExistence(timeout: 5))
        app.buttons["vocal-stop"].tap()
        reopenHistory(chinese: pad)
        checkAttempt("abandoned", counts: "0 / 1", title: pad ? "本轮提前结束" : "Abandoned round")
        tap("vocal-attempt-delete")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "取消" : "Cancel"].firstMatch.tap()
        tap("vocal-attempt-delete")
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons[pad ? "删除进度记录" : "Delete checkpoint"].firstMatch.tap()
        let empty = app.staticTexts[pad ? "还没有训练记录" : "No sessions yet"]
        XCTAssertTrue(empty.waitForExistence(timeout: 6))
        reopenHistory(chinese: pad)
        XCTAssertTrue(empty.waitForExistence(timeout: 6))
    }

    func testProgressAssessmentSceneLossKeepsOnlyFinishedCount() {
        open("matching")
        tap("vocal-feedback")
        app.buttons["Unassisted assessment"].firstMatch.tap()
        target()
        progressConsent()
        start()
        let second = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Trial 2 of 3"),
                                               object: app.staticTexts["vocal-trial"])
        XCTAssertEqual(XCTWaiter.wait(for: [second], timeout: 12), .completed)
        leaveAndReturn()
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["vocal-stop"].exists)
        progressConsent(enable: false)
        reopenHistory()
        checkAttempt("abandoned", counts: "1 / 3", title: "Unassisted assessment")
    }

    func testProgressDeniedAndCompletedLeaveNoCheckpoint() {
        open("control", fixture: "deny")
        progressConsent()
        start()
        XCTAssertTrue(app.staticTexts["Microphone access was denied. You can change it in Settings."].waitForExistence(timeout: 6))
        reopenHistory()
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 6))
        app.terminate()
        open("control", fixture: "silence")
        progressConsent()
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 6))
        reopenHistory()
        XCTAssertTrue(app.buttons["vocal-history"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["vocal-attempt-delete"].firstMatch.exists)
    }

    func testA4RetainedVocalReportTitleFollowsLanguage() {
        open("control")
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        // Relaunch without a language argument that pins UserDefaults.
        app.launchArguments = ["-appearance", "light"]
        app.launch()
        tab("settings", "Settings")
        let english = app.segmentedControls["language"].buttons["English"]
        XCTAssertTrue(english.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !english.isSelected { english.tap() }
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(primaryTab(app, "history").wait(for: \.label, toEqual: "History", timeout: 5))
        tab("history", "History")
        tap("vocal-reports")
        let session = app.descendants(matching: .any)["vocal-session"].firstMatch
        reveal(session)
        XCTAssertTrue(session.exists)
        func language(_ chinese: Bool) {
            tab("settings", "Settings")
            let choice = app.segmentedControls["language"].buttons[chinese ? "简体中文" : "English"]
            XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 5))
            choice.tap()
            XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 5))
            XCTAssertTrue(app.navigationBars[chinese ? "设置" : "Settings"].waitForExistence(timeout: 5))
            XCTAssertTrue(primaryTab(app, "history").wait(for: \.label, toEqual: chinese ? "记录" : "History", timeout: 5))
            tab("history", "History")
            reveal(session)
            XCTAssertTrue(session.label.contains(chinese ? "向上滑音" : "Glide up"))
            let title = chinese ? "人声训练报告" : "Vocal reports"
            let heading = pad ? app.staticTexts[title].firstMatch : app.navigationBars[title]
            XCTAssertTrue(heading.waitForExistence(timeout: 6), title)
            reveal(session)
            XCTAssertTrue(session.exists)
            XCTAssertFalse(app.buttons["vocal-start"].exists)
            snapshot(chinese ? "A4-Report-ZH" : "A4-Report-EN")
        }
        language(true)
        language(false)
    }

    func testProgressSlowInputRecordsInvalidWithoutFeedback() {
        open("matching", fixture: "trickle")
        tap("vocal-feedback")
        app.buttons["Delayed feedback"].firstMatch.tap()
        target()
        progressConsent()
        start()
        XCTAssertTrue(app.staticTexts["Microphone stopped. Tap Start to try again."].waitForExistence(timeout: 12))
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        reopenHistory()
        checkAttempt("invalid", counts: "0 / 1", title: "Invalid round")
    }

    private func reveal(_ item: XCUIElement, preferUp: Bool = true) {
        func visible() -> Bool {
            guard item.isHittable else { return false }
            let home = primaryTab(app, "home")
            let bottom = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
            return item.frame.midY < bottom - 4
        }
        for _ in 0..<30 where !visible() {
            if item.exists {
                if item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            } else if preferUp { app.swipeUp(velocity: .slow) }
            else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(visible(), item.identifier)
    }

    private func saveWithConditions(reusing: Bool) {
        func enable(_ id: String) {
            let item = app.switches[id].firstMatch
            reveal(item)
            XCTAssertEqual(item.value as? String, "0")
            item.switches.firstMatch.tap()
            XCTAssertEqual(item.value as? String, "1")
        }
        enable("vocal-setup-consent")
        enable("vocal-conditions-consent")
        let save = app.buttons["vocal-save"].firstMatch
        XCTAssertFalse(save.isEnabled)
        if !reusing {
            for (i, name) in ["device", "system", "output", "microphone", "volume", "noise"].enumerated() {
                let field = app.textFields["vocal-condition-" + name].firstMatch
                reveal(field)
                field.tap()
                let value = String(101 + i)
                field.typeText(value + "\n")
                XCTAssertEqual(field.value as? String, value)
            }
            snapshot("Environment")
        } else {
            tap("vocal-conditions-reuse")
            XCTAssertEqual(app.textFields["vocal-condition-device"].firstMatch.value as? String, "101")
        }
        enable("vocal-indicators-consent")
        reveal(save)
        XCTAssertTrue(save.isEnabled)
        save.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
    }

    private func selectTrends() {
        let segmented = app.segmentedControls.buttons.element(boundBy: 1)
        let menu = app.buttons["performance-mode"].firstMatch
        for _ in 0..<3 where !segmented.isHittable && !menu.isHittable { app.swipeDown() }
        if segmented.isHittable {
            segmented.tap()
        } else {
            tap("performance-mode")
            app.buttons[pad ? "趋势" : "Trends"].firstMatch.tap()
        }
    }

    private func showTrends() {
        selectTrends()
        let group = app.descendants(matching: .any)["performance-series-0"].firstMatch
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        reveal(group)
    }

    func testFilteredFeedbackPairsAndTrends() {
        open("matching")
        target()
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        saveWithConditions(reusing: false)
        app.terminate()
        app.launch()
        tab("training", "Training")
        tap("vocal-matching")
        XCTAssertTrue(app.staticTexts["vocal-synthetic"].waitForExistence(timeout: 6))
        tap("vocal-feedback")
        app.buttons["Unassisted assessment"].firstMatch.tap()
        target()
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 30))
        saveWithConditions(reusing: true)
        if pad { app.launchArguments = ["-language", "zh-Hans"] }
        reopenHistory(chinese: pad)
        tap("vocal-reports")
        tap("vocal-performance")
        let pair = app.descendants(matching: .any)["performance-pair-0"].firstMatch
        XCTAssertTrue(pair.waitForExistence(timeout: 6))
        let text = pair.label + " " + (pair.value as? String ?? "")
        XCTAssertTrue(text.contains("1 / 1") && text.contains("3 / 3"), text)
        XCTAssertFalse(text.contains("Hz") || text.contains("440"), text)
        snapshot("Pairs")
        showTrends()
        snapshot("Trends")
        leaveAndReturn()
        XCTAssertTrue(app.buttons["vocal-performance"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["performance-close"].exists)
        tap("vocal-filters")
        tap("vocal-mode")
        app.buttons[pad ? "测评" : "Assessment"].firstMatch.tap()
        tap("vocal-filters")
        tap("vocal-performance")
        XCTAssertTrue(app.staticTexts["performance-gap"].waitForExistence(timeout: 5))
        XCTAssertFalse(pair.exists)
        snapshot("Filtered")
        tap("performance-close")
    }

    private func showHomeVocal() {
        let toggle = app.buttons["home-vocal"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 8))
        for _ in 0..<14 where !toggle.isHittable || toggle.frame.maxY > app.frame.maxY - 100 {
            if toggle.frame.maxY > 0 && toggle.frame.minY < 80 { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(toggle.isHittable)
        toggle.tap()
    }

    func testHomeVocalOverviewAndBackgroundRevocation() {
        open("control", chinese: pad)
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        saveWithConditions(reusing: false)
        app.terminate()
        app.launch()
        let group = app.descendants(matching: .any)["home-vocal-group-0"].firstMatch
        XCTAssertFalse(group.exists)
        showHomeVocal()
        XCTAssertTrue(group.waitForExistence(timeout: 7))
        reveal(group)
        XCTAssertTrue(group.label.contains("n=1"), group.label)
        XCTAssertFalse(group.label.contains("101") || group.label.contains("Hz"))
        snapshot("HomeGroup")
        // This is a read-only label, not a control. Check the localized AX
        // label and the entire row's bounds inside the unobscured viewport.
        let title = pad ? "音高走向或平稳保持是否正确" : "Direction or steady correct"
        let direction = app.staticTexts.matching(NSPredicate(format: "label == %@", title)).firstMatch
        let viewport = app.frame.inset(by: UIEdgeInsets(top: 100, left: 0, bottom: pad ? 46 : 105, right: 0))
        for _ in 0..<10 {
            if direction.exists, !direction.frame.isEmpty, viewport.contains(direction.frame) { break }
            app.swipeUp(velocity: .slow)
        }
        snapshot("HomePoint")
        XCTAssertTrue(direction.exists, app.debugDescription)
        XCTAssertFalse(direction.frame.isEmpty)
        XCTAssertTrue(viewport.contains(direction.frame), direction.debugDescription)
        leaveAndReturn()
        XCTAssertTrue(group.waitForNonExistence(timeout: 5))
        XCTAssertFalse(direction.exists)
        showHomeVocal()
        XCTAssertTrue(group.waitForExistence(timeout: 5))
        tab("history", "History")
        tab("home", "Home")
        XCTAssertTrue(group.waitForNonExistence(timeout: 5))
    }

    func testDeviceResultsRequireFreshFileConsent() {
        open("control", chinese: pad, systemAppearance: true)
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        reveal(app.buttons["vocal-save"].firstMatch)
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        tab("settings", "Settings")
        openDataPrivacy(app)
        func press(_ id: String) {
            let button = app.buttons[id].firstMatch
            for _ in 0..<10 where !button.exists || !button.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.isHittable, id)
            button.tap()
        }
        press("files-backups")
        press("vocal-files")
        press("voice-device")
        XCTAssertTrue(app.staticTexts["voice-count"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["voice-count"].label.contains("1"))
        snapshot("BackupDevice")
        let confirm = app.buttons["voice-confirm"].firstMatch
        reveal(confirm)
        XCTAssertFalse(confirm.isEnabled)
        let grant = app.switches["voice-grant"].firstMatch
        let toggle = grant.switches.firstMatch
        (toggle.exists ? toggle : grant).tap()
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        press("voice-cancel")
        press("voice-device")
        reveal(confirm)
        XCTAssertFalse(confirm.isEnabled)
    }

    func testPerformanceMissingSetup() {
        open("control", chinese: pad)
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        reveal(app.buttons["vocal-save"].firstMatch)
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        showHomeVocal()
        XCTAssertTrue(app.staticTexts["home-vocal-ineligible"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["home-vocal-group-0"].exists)
        snapshot("HomeExcluded")
        reopenHistory(chinese: pad)
        reveal(app.buttons["vocal-reports"].firstMatch)
        tap("vocal-reports")
        tap("vocal-performance")
        let gap = app.staticTexts["performance-gap"].firstMatch
        XCTAssertTrue(gap.waitForExistence(timeout: 6))
        reveal(gap)
        XCTAssertFalse(app.descendants(matching: .any)["performance-pair-0"].firstMatch.exists)
        snapshot("MissingSetup")
        selectTrends()
        XCTAssertTrue(app.staticTexts["performance-no-series"].waitForExistence(timeout: 5))
        XCTAssertTrue(gap.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["performance-series-0"].firstMatch.exists)
        tap("performance-close")
    }

    func testLocalConditionsAndMatchedRounds() {
        open("control", chinese: pad)
        for index in 0...1 {
            start()
            XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
            saveWithConditions(reusing: index > 0)
        }
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.buttons["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 7))
        reveal(row)
        row.tap()
        reveal(app.staticTexts[pad ? "本机指标" : "Local indicators"].firstMatch)
        let review = app.buttons[pad ? "查看训练条件和比较" : "View conditions and comparison"].firstMatch
        reveal(review)
        review.tap()
        let comparison = app.staticTexts[pad ? "同条件的本机训练" : "Matching local rounds"].firstMatch
        reveal(comparison)
        snapshot("LocalComparison")
        let selected = app.staticTexts[pad ? "所选轮次" : "Selected round"].firstMatch
        reveal(selected)
        let direction = app.staticTexts.matching(NSPredicate(format: "label == %@",
            pad ? "音高走向或平稳保持是否正确" : "Direction or steady correct"))
        XCTAssertGreaterThanOrEqual(direction.count, 2)
        reveal(direction.element(boundBy: direction.count - 1))
        snapshot("SelectedRound")
        leaveAndReturn()
        XCTAssertFalse(selected.exists)
        XCTAssertFalse(comparison.exists)
        reopenHistory(chinese: pad)
        tap("vocal-reports")
        tap("vocal-performance")
        XCTAssertTrue(app.staticTexts["performance-gap"].waitForExistence(timeout: 5))
        showTrends()
        snapshot("ControlTrend")
    }

    func testOptInIndicatorsWithoutTraces() {
        open("matching", chinese: pad)
        target()
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 12))
        let consent = app.switches["vocal-indicators-consent"].firstMatch
        func reveal(_ element: XCUIElement) {
            for _ in 0..<9 where !element.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(element.isHittable)
        }
        reveal(consent)
        XCTAssertEqual(consent.value as? String, "0")
        consent.switches.firstMatch.tap()
        XCTAssertEqual(consent.value as? String, "1")
        leaveAndReturn()
        XCTAssertTrue(consent.waitForExistence(timeout: 6))
        reveal(consent)
        XCTAssertEqual(consent.value as? String, "0")
        consent.switches.firstMatch.tap()
        XCTAssertFalse(app.buttons["vocal-save-traces"].exists)
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.buttons["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 7))
        reveal(row)
        row.tap()
        reveal(app.staticTexts[pad ? "本机指标" : "Local indicators"].firstMatch)
        reveal(app.staticTexts[pad ? "初始偏差" : "Initial error"].firstMatch)
        reveal(app.staticTexts[pad ? "达标用时" : "Time to hold"].firstMatch)
        XCTAssertFalse(app.staticTexts[pad ? "已保存的音高轨迹" : "Saved pitch traces"].exists)
        snapshot("MatchingIndicators")
    }

    func testOptInCannotSurviveSceneLoss() {
        open("control", chinese: pad)
        start()
        let result = app.staticTexts["vocal-result"]
        XCTAssertTrue(result.waitForExistence(timeout: 10))
        let consent = app.switches["vocal-setup-consent"].firstMatch
        for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(consent.isHittable)
        XCTAssertEqual(consent.value as? String, "0")
        consent.switches.firstMatch.tap()
        XCTAssertEqual(consent.value as? String, "1")
        let conditions = app.switches["vocal-conditions-consent"].firstMatch
        for _ in 0..<5 where !conditions.isHittable { app.swipeUp(velocity: .slow) }
        conditions.switches.firstMatch.tap()
        XCTAssertTrue(app.textFields["vocal-condition-device"].firstMatch.exists)
        snapshot("OptedIn")
        leaveAndReturn()
        XCTAssertTrue(app.staticTexts["vocal-synthetic"].waitForExistence(timeout: 8))
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(consent.isHittable)
        XCTAssertEqual(consent.value as? String, "0")
        XCTAssertEqual(conditions.value as? String, "0")
        XCTAssertFalse(app.textFields["vocal-condition-device"].firstMatch.exists)
        snapshot("SceneReset")
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.buttons["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 7))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        let setup = app.staticTexts[pad ? "已保存的设置" : "Saved setup"].firstMatch
        let rate = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " Hz")).firstMatch
        let delete = app.buttons.matching(NSPredicate(format: "label == %@", pad ? "删除摘要" : "Delete summary")).firstMatch
        for _ in 0..<5 where !delete.isHittable {
            XCTAssertFalse(setup.exists || rate.exists)
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(delete.isHittable)
        XCTAssertFalse(setup.exists || rate.exists)
        snapshot("NoSetupAfterSceneLoss")
    }

    func testSceneLossDiscardsOfferedTracesButKeepsTheSummary() {
        open("control", chinese: pad)
        let consent = app.switches["vocal-trace-consent"].firstMatch
        for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(consent.isHittable)
        consent.switches.firstMatch.tap()
        XCTAssertEqual(consent.value as? String, "1")
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        let withTraces = app.buttons["vocal-save-traces"].firstMatch
        for _ in 0..<4 where !withTraces.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(withTraces.isHittable)
        leaveAndReturn()
        XCTAssertTrue(app.buttons["vocal-save"].waitForExistence(timeout: 8))
        XCTAssertFalse(withTraces.exists)
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.descendants(matching: .any)["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        let remove = app.buttons.matching(NSPredicate(format: "label == %@", pad ? "删除摘要" : "Delete summary")).firstMatch
        for _ in 0..<4 where !remove.isHittable {
            XCTAssertFalse(app.staticTexts[pad ? "已保存的音高轨迹" : "Saved pitch traces"].firstMatch.exists)
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(remove.isHittable)
        XCTAssertFalse(app.staticTexts[pad ? "已保存的音高轨迹" : "Saved pitch traces"].firstMatch.exists)
    }

    func testTraceChoiceIsSeparateAndExpiresAfterOneRound() {
        open("control", chinese: pad)
        let consent = app.switches["vocal-trace-consent"].firstMatch
        for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(consent.isHittable)
        XCTAssertEqual(consent.value as? String, "0")
        consent.switches.firstMatch.tap()
        XCTAssertEqual(consent.value as? String, "1")
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        let confirm = app.buttons["vocal-save-traces"].firstMatch
        for _ in 0..<4 where !confirm.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(confirm.isHittable)
        XCTAssertTrue(app.buttons["vocal-save"].exists)
        snapshot("TraceOptions")
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertEqual(consent.value as? String, "0")
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        tab("history", "History")
        let rows = app.buttons.matching(identifier: "vocal-history")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 6))
        XCTAssertEqual(rows.count, 2)
        let first = rows.element(boundBy: 0)
        for _ in 0..<4 where !first.isHittable { app.swipeUp() }
        first.tap()
        let heading = app.staticTexts[pad ? "已保存的音高轨迹" : "Saved pitch traces"].firstMatch
        let result = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", pad ? "有效发声时间占比" : "Voiced time"
        )).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 5))
        XCTAssertFalse(heading.exists)
        first.tap()
        let second = rows.element(boundBy: 1)
        for _ in 0..<4 where !second.isHittable { app.swipeUp() }
        second.tap()
        let plot = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS %@", pad ? "音高范围：" : "Range:"
        )).firstMatch
        for _ in 0..<5 where !plot.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(heading.exists && plot.isHittable)
        XCTAssertTrue(plot.label.contains("440"))
        XCTAssertFalse(app.staticTexts[pad ? "已保存的设置" : "Saved setup"].firstMatch.exists)
        snapshot("LocalTrace")
    }

    func testSetupConsentIsPerRoundAndSurvivesOnlyWithSavedSummary() {
        open("control", chinese: pad)
        let consent = app.switches["vocal-setup-consent"].firstMatch
        func finish() {
            start()
            XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
            for _ in 0..<4 where !consent.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(consent.isHittable)
            XCTAssertEqual(consent.value as? String, "0")
        }
        finish()
        let control = consent.switches.firstMatch
        XCTAssertTrue(control.isHittable)
        control.tap()
        XCTAssertEqual(consent.value as? String, "1")
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        finish()
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.descendants(matching: .any)["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 6))
        for _ in 0..<4 where !row.isHittable { app.swipeUp() }
        row.tap()
        snapshot("ExpandedHistory")
        let setup = app.staticTexts[pad ? "已保存的设置" : "Saved setup"].firstMatch
        for _ in 0..<4 where !setup.isHittable { app.swipeUp(velocity: .slow) }
        if !setup.isHittable { print(app.debugDescription) }
        XCTAssertTrue(setup.isHittable)
        let rates = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " Hz")).firstMatch
        for _ in 0..<3 where !rates.isHittable { app.swipeUp(velocity: .slow) }
        if !rates.isHittable { print(app.debugDescription) }
        XCTAssertTrue(rates.isHittable)
        XCTAssertEqual(rates.label.filter { $0.isNumber }, "16000")
        snapshot("LocalSetup")
        tap("vocal-reports")
        let report = app.descendants(matching: .any)["vocal-session"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout: 6))
        for _ in 0..<4 where !report.isHittable { app.swipeUp() }
        report.tap()
        let single = app.buttons.matching(NSPredicate(
            format: "label == %@", pad ? "将本次训练导出为 JSON" : "Export this session as JSON"
        )).firstMatch
        for _ in 0..<4 where !single.isHittable {
            XCTAssertFalse(setup.exists)
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(single.isHittable)
        XCTAssertFalse(setup.exists)
        snapshot("NoSetupInReports")
    }

    func testControlSaveAndRelaunch() throws {
        open("control")
        tap("vocal-motion")
        app.buttons["Hold steady"].firstMatch.tap()
        snapshot("Control")
        start()
        XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 4))
        snapshot("Live")
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 9))
        XCTAssertTrue(app.staticTexts["Goal reached"].exists)
        snapshot("Result")
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        // A second ID makes the all-vs-single consent check meaningful.
        start()
        XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 9))
        tap("vocal-save")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-saved"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        if pad { app.launchArguments = ["-language", "zh-Hans"] }
        app.launch()
        let recent = app.descendants(matching: .any)["recent-session"].firstMatch
        for _ in 0..<5 where !recent.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(recent.isHittable)
        XCTAssertTrue(recent.label.contains(pad ? "音高控制 · 练习" : "Pitch Control · Practice"))
        XCTAssertFalse(app.descendants(matching: .any)["recent-assessment"].firstMatch.exists)
        XCTAssertEqual(app.staticTexts["recent-count"].label, pad ? "已保存 2 次训练" : "Saved sessions · 2")
        snapshot("RecentTraining")
        tab("history", "History")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-history"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts[pad ? "还没有训练记录" : "No sessions yet"].exists)
        XCTAssertFalse(app.buttons["response-details-1"].exists)
        snapshot("History")
        tap("vocal-reports")
        XCTAssertTrue(app.descendants(matching: .any)["vocal-session"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[pad ? "已保存的训练" : "Saved sessions"].exists)
        snapshot("Reports")
        tap("vocal-filters")
        tap("vocal-module")
        app.buttons[pad ? "单音匹配" : "Vocal Pitch Matching"].firstMatch.tap()
        // Matching adds tolerance and hold rows. At accessibility sizes
        // the empty state can be below the lazy list's loaded range.
        func checkEmptySelection() {
            let emptyResults = app.staticTexts["vocal-empty"]
            for _ in 0..<3 where !emptyResults.isHittable { app.swipeUp() }
            XCTAssertTrue(emptyResults.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["vocal-preview"].exists)
        }
        func revealModule() {
            for _ in 0..<3 where !app.buttons["vocal-module"].isHittable { app.swipeDown() }
            XCTAssertTrue(app.buttons["vocal-module"].isHittable)
        }
        checkEmptySelection()
        tap("vocal-reset")
        revealModule()
        func checkMode(_ expected: String) {
            let picker = app.buttons["vocal-mode"]
            XCTAssertTrue(picker.wait(for: \.isHittable, toEqual: true, timeout: 5))
            XCTAssertTrue(picker.label.contains(pad ? "模式" : "Mode"))
            XCTAssertTrue(picker.label.contains(expected) || picker.value as? String == expected)
        }
        checkMode(pad ? "所有模式" : "All modes")
        tap("vocal-mode")
        let assessment = pad ? "测评" : "Assessment"
        app.buttons[assessment].firstMatch.tap()
        checkEmptySelection()
        revealModule()
        tap("vocal-module")
        app.buttons[pad ? "音高控制" : "Pitch Control"].firstMatch.tap()
        checkMode(assessment)
        snapshot("AssessmentFilter")
        checkEmptySelection()
        tap("vocal-reset")
        revealModule()
        checkMode(pad ? "所有模式" : "All modes")
        tap("vocal-module")
        app.buttons[pad ? "音高控制" : "Pitch Control"].firstMatch.tap()
        tap("vocal-mode")
        app.buttons[pad ? "练习" : "Practice"].firstMatch.tap()
        checkMode(pad ? "练习" : "Practice")
        snapshot("PracticeFilter")
        tap("vocal-measurability")
        app.buttons[pad ? "均不可测" : "None measurable"].firstMatch.tap()
        checkEmptySelection()
        revealModule()
        tap("vocal-measurability")
        let measured = pad ? "全部可测" : "All measurable"
        app.buttons[measured].firstMatch.tap()
        let measurement = app.buttons["vocal-measurability"]
        XCTAssertTrue(measurement.label.contains(pad ? "可测题目" : "Measurable trials"))
        XCTAssertTrue(measurement.label.contains(measured) || measurement.value as? String == measured)
        snapshot("MeasuredFilter")
        XCTAssertTrue(app.staticTexts["vocal-empty"].waitForNonExistence(timeout: 5))
        // At accessibility sizes the expanded filters can leave the header above the viewport.
        let header = app.buttons["vocal-filters"]
        for _ in 0..<3 where !header.isHittable { app.swipeDown() }
        XCTAssertTrue(header.isHittable)
        header.tap()
        tap("vocal-format")
        app.buttons[pad ? "逐题明细 CSV" : "Trial CSV"].firstMatch.tap()
        tap("vocal-preview")
        let consent = app.alerts[pad ? "导出已保存的人声训练成绩？" : "Export saved vocal results?"]
        XCTAssertTrue(consent.waitForExistence(timeout: 4))
        XCTAssertTrue(consent.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@", "pitchlab-vocal-trials.csv"
        )).firstMatch.exists)
        XCTAssertTrue(consent.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@", pad ? "共 2 次训练" : "Selected sessions · 2"
        )).firstMatch.exists)
        snapshot("Consent")
        consent.buttons[pad ? "取消" : "Cancel"].tap()
        XCTAssertTrue(consent.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["vocal-preview"].isEnabled)

        let session = app.descendants(matching: .any)["vocal-session"].firstMatch
        for _ in 0..<3 where !session.isHittable { app.swipeUp() }
        XCTAssertTrue(session.isHittable)
        session.tap()
        let single = app.buttons.matching(NSPredicate(
            format: "label == %@", pad ? "将本次训练导出为 JSON" : "Export this session as JSON"
        )).firstMatch
        for _ in 0..<3 where !single.isHittable { app.swipeUp() }
        XCTAssertTrue(single.isHittable)
        XCTAssertFalse(app.buttons["response-details-1"].exists)
        single.tap()
        XCTAssertTrue(consent.waitForExistence(timeout: 5))
        XCTAssertTrue(consent.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            "pitchlab-vocal-report.json", pad ? "共 1 次训练" : "Selected sessions · 1"
        )).firstMatch.exists)
        snapshot("SingleConsent")
        consent.buttons[pad ? "继续选择文件位置" : "Continue to Files"].tap()
        // Verify the real system picker but never select a destination or save.
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let cancel = try XCTUnwrap(app.buttons.matching(NSPredicate(
            format: "label IN %@", ["Cancel", "取消"] as NSArray
        )).allElementsBoundByIndex.first(where: { $0.isHittable && $0.frame.width >= 24 }))
        cancel.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertTrue(session.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts.firstMatch.exists)

        // Cancel once, then remove only the expanded control summary.
        let deleteTitle = pad ? "删除摘要" : "Delete summary"
        let remove = app.buttons.matching(NSPredicate(format: "label == %@", deleteTitle)).firstMatch
        let confirmation = app.alerts[pad ? "删除这条人声练习摘要？" : "Delete this vocal summary?"]
        for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.isHittable && remove.isEnabled)
        remove.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        XCTAssertTrue(confirmation.staticTexts.containing(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@",
            pad ? "保持平稳" : "Hold steady", pad ? "无法撤销" : "cannot be undone"
        )).firstMatch.exists)
        snapshot("DeleteConsent")
        confirmation.buttons[pad ? "取消" : "Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        let count = app.buttons["vocal-preview"]
        for _ in 0..<3 where !count.isHittable { app.swipeDown() }
        XCTAssertEqual(count.label, pad ? "确认导出范围（2 次）" : "Review export (2)")
        for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
        remove.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons[deleteTitle].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        for _ in 0..<3 where !count.isHittable { app.swipeDown() }
        let remaining = pad ? "确认导出范围（1 次）" : "Review export (1)"
        XCTAssertTrue(count.wait(for: \.label, toEqual: remaining, timeout: 5))
        app.terminate()
        app.launch()
        tab("history", "History")
        tap("vocal-reports")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertTrue(count.wait(for: \.label, toEqual: remaining, timeout: 5))

        // Relaunch to open the ordinary History list without depending on
        // navigation bar placement or on the language of the back button.
        app.terminate()
        app.launch()
        tab("history", "History")
        let row = app.descendants(matching: .any)["vocal-history"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        for _ in 0..<3 where !remove.isHittable { app.swipeUp() }
        XCTAssertTrue(remove.isHittable)
        remove.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons[pad ? "取消" : "Cancel"].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        XCTAssertTrue(remove.isHittable)
        remove.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons[deleteTitle].tap()
        XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5))
        let empty = app.staticTexts[pad ? "还没有训练记录" : "No sessions yet"]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        XCTAssertFalse(row.exists)
        snapshot("HistoryAfterLastDeletion")
        reveal(app.buttons["comparison-files"].firstMatch)
        XCTAssertFalse(app.buttons["vocal-reports"].exists)
    }

    func testSilenceAndStopDoNotCountAsMiss() {
        open("control", fixture: "silence", chinese: true)
        start()
        let stop = app.buttons["vocal-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        stop.tap()
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["response-details-1"].exists)
        start()
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["有效音高不足，无法判定"].exists)
        tap("response-details-1")
        XCTAssertTrue(app.staticTexts["暂无数据"].firstMatch.exists)
        snapshot("Silence")
    }

    func testDelayedFeedbackAppearsOnlyAtCompletion() {
        open("matching")
        tap("vocal-feedback")
        app.buttons["Delayed feedback"].firstMatch.tap()
        target()
        start()
        XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["vocal-replay"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["vocal-live"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["response-details-1"].exists)
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 9))
        XCTAssertTrue(app.staticTexts["Goal reached"].exists)
        XCTAssertFalse(app.staticTexts["Reference replayed"].exists)
        tap("response-details-1")
        XCTAssertTrue(app.staticTexts["Time to hold"].exists)
        XCTAssertTrue(app.staticTexts["In tune during voiced time"].exists)
        let negativeZero = app.staticTexts.matching(NSPredicate(
            format: "label IN %@", ["-0.0 cents", "−0.0 cents"] as NSArray
        ))
        XCTAssertEqual(negativeZero.count, 0)
        // DisclosureGroup can propagate its own identifier to expanded content.
        // Resolve each unique spoken label, then require its own value.
        for title in ["Initial error", "Error reduction"] {
            let matches = app.otherElements.matching(NSPredicate(format: "label == %@", title))
            let row = matches.firstMatch
            XCTAssertTrue(row.waitForExistence(timeout: 5))
            for _ in 0..<3 where !row.isHittable || row.frame.maxY > app.frame.maxY - 90 { app.swipeUp() }
            XCTAssertTrue(row.isHittable)
            XCTAssertEqual(matches.count, 1)
            XCTAssertEqual(row.label, title)
            XCTAssertEqual(row.value as? String, "0.0 cents")
        }
        snapshot("DelayedDetails")
    }

    func testSlowInputInterruptsWithoutPublishingDelayedFeedback() {
        open("matching", fixture: "trickle")
        tap("vocal-feedback")
        app.buttons["Delayed feedback"].firstMatch.tap()
        target()
        start()
        XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["vocal-replay"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["vocal-live"].firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Microphone stopped. Tap Start to try again."].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["vocal-stop"].exists)
        XCTAssertFalse(app.staticTexts["vocal-result"].exists)
        XCTAssertFalse(app.buttons["response-details-1"].exists)
        XCTAssertFalse(app.buttons["vocal-save"].exists)
    }

    func testMatchingGuidedReplay() {
        open("matching")
        target()
        snapshot("Setup")
        start()
        let replay = app.buttons["vocal-replay"]
        XCTAssertTrue(replay.waitForExistence(timeout: 5))
        replay.tap()
        XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 5))
        XCTAssertFalse(replay.exists)
        snapshot("Matching")
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 9))
        XCTAssertTrue(app.staticTexts["Reference replayed"].exists)
        XCTAssertTrue(app.staticTexts["Goal reached"].exists)
        snapshot("MatchResult")
    }

    func testMatchingAssessmentConcealsIntermediateScores() {
        open("matching")
        tap("vocal-feedback")
        app.buttons["Unassisted assessment"].firstMatch.tap()
        target()
        start()
        let trial = app.staticTexts["vocal-trial"]
        for index in 1...3 {
            let expected = NSPredicate(format: "label == %@", "Trial \(index) of 3")
            let current = XCTNSPredicateExpectation(predicate: expected, object: trial)
            XCTAssertEqual(XCTWaiter.wait(for: [current], timeout: 10), .completed)
            XCTAssertTrue(app.staticTexts["vocal-respond"].waitForExistence(timeout: 4))
            XCTAssertFalse(app.buttons["vocal-replay"].exists)
            XCTAssertFalse(app.descendants(matching: .any)["vocal-live"].firstMatch.exists)
            XCTAssertFalse(app.staticTexts["vocal-result"].exists)
            XCTAssertFalse(app.buttons["response-details-1"].exists)
        }
        snapshot("Assessment")
        XCTAssertTrue(app.staticTexts["vocal-result"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Goal reached").count, 3)
        for index in 1...3 { XCTAssertTrue(app.buttons["response-details-\(index)"].exists) }
    }
}
#endif
