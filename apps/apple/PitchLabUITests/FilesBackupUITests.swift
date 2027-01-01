#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class FilesBackupUITests: XCTestCase {
    private let app = XCUIApplication()
    private var pad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private var confirm: XCUIElement { app.buttons["files-confirm"].firstMatch }

    private func snapshot(_ title: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Files" + title
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func tab(_ id: String, _ label: String) {
        let button = primaryTab(app, id)
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
    }

    private func reach(_ item: XCUIElement) {
        if item.wait(for: \.isHittable, toEqual: true, timeout: 1) { return }
        for _ in 0..<9 where !item.isHittable {
            if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
            else { app.swipeUp(velocity: .slow) }
        }
        XCTAssertTrue(item.isHittable, item.identifier)
    }

    private func tap(_ id: String) {
        let button = app.buttons[id].firstMatch
        reach(button)
        button.tap()
    }

    private func launch(systemAppearance: Bool = false) {
        continueAfterFailure = false
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en"]
        // The Web settings test can leave a dark override in this simulator.
        if systemAppearance { app.launchArguments += ["-appearance", "system"] }
        app.launch()
        tab("settings", "Settings")
        openDataPrivacy(app)
        tap("files-backups")
        XCTAssertTrue(app.buttons["files-select"].waitForExistence(timeout: 8))
    }

    private func cancelPicker() {
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"] as NSArray)).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20))
        cancel.tap()
        XCTAssertTrue(app.buttons["files-select"].waitForExistence(timeout: 8))
    }

    func testCancelAndExportOnlySettings() {
        launch()
        tap("files-select")
        cancelPicker()
        tap("files-apple")
        XCTAssertTrue(app.staticTexts["files-count"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["files-count"].label.contains("0"))
        XCTAssertFalse(app.switches["files-authorize"].exists)
        tap("files-cancel")
        tap("files-web")
        XCTAssertTrue(app.staticTexts["files-name"].waitForExistence(timeout: 6))
        XCTAssertEqual(app.staticTexts["files-name"].label, "pitchlab-web-backup.json")
        snapshot("SettingsOnly")
        tap("files-confirm")
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        cancelPicker()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    }

    // Opt in only on a disposable simulator pre-seeded with the synthetic
    // files described in docs/apple/DEVELOPMENT.md. Never browse a user's Files.
    private func requireFixture() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PITCHLAB_FILES_FIXTURE"] == "isolated")
    }

    private func pick(_ filename: String, voice: Bool = false) {
        tap(voice ? "voice-choose" : "files-select")
        let local = app.staticTexts[pad ? "On My iPad" : "On My iPhone"].firstMatch
        let item = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
        let browse = app.buttons["Browse"].firstMatch
        let browseTab = app.tabBars.buttons["Browse"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["Cancel"].firstMatch.waitForExistence(timeout: 35))
        if !pad {
            // Compact Files can display the previous directory briefly
            // before restoring Recents. A stale cell is not a selection.
            // Wait for the actual system picker tab and explicitly browse
            // local storage before looking up the synthetic file.
            let pickerBrowse = app.tabBars["DOC.browsingModeTabBar"].buttons["Browse"]
            if pickerBrowse.waitForExistence(timeout: 5) {
                if !pickerBrowse.isSelected { pickerBrowse.tap() }
                XCTAssertTrue(pickerBrowse.wait(for: \.isSelected, toEqual: true, timeout: 5))
            }
        }
        if !item.exists && !local.exists && browseTab.exists { browseTab.tap() }
        if !item.exists && !local.exists && browse.isHittable { browse.tap() }
        if !item.exists && local.waitForExistence(timeout: 3) && local.isHittable { local.tap() }
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        let ready = filename == "PitchLabPrefs" ? item : app.cells.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@",
                                                   filename + ".json,", "KB")).firstMatch
        XCTAssertTrue(ready.wait(for: \.isHittable, toEqual: true, timeout: 12))
        if !pad {
            let pickerBar = app.tabBars["DOC.browsingModeTabBar"]
            if pickerBar.exists {
                let fileGrid = app.collectionViews["File View"]
                XCTAssertTrue(fileGrid.waitForExistence(timeout: 5))
                // On SE, the system Files tab bar floats over the last
                // grid row. isHittable alone does not guarantee that the
                // intended coordinate lands above that bar.
                func fullyVisible() -> Bool {
                    ready.isHittable && ready.frame.maxY <= pickerBar.frame.minY - 8
                        && ready.frame.minY >= fileGrid.frame.minY + 50
                }
                for _ in 0..<6 where !fullyVisible() {
                    let start = fileGrid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72))
                    let end = fileGrid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                    start.press(forDuration: 0.05, thenDragTo: end)
                }
                XCTAssertTrue(fullyVisible(), "Fixture must be wholly above the Files tab bar")
                XCTAssertTrue(pickerBar.buttons["Browse"].isSelected)
            }
        }
        ready.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 1) && open.isHittable { open.tap() }
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))
        if !pad {
            XCTAssertTrue(app.tabBars["DOC.browsingModeTabBar"].waitForNonExistence(timeout: 8))
        }
        XCTAssertTrue(app.staticTexts[voice ? "voice-new" : "files-new"].waitForExistence(timeout: 10))
    }

    private func authorize() {
        let grant = app.switches["files-authorize"].firstMatch
        reach(grant)
        // At accessibility sizes the switch can enter the visible part of
        // the lazy Form while the next row has not yet been instantiated.
        for _ in 0..<3 where !confirm.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(confirm.exists)
        XCTAssertFalse(confirm.isEnabled)
        reach(grant)
        let control = grant.switches.firstMatch
        (control.exists ? control : grant).tap()
        XCTAssertTrue(confirm.wait(for: \.isEnabled, toEqual: true, timeout: 5))
    }

    // Run before any settings imports on a fresh, disposable simulator.
    func testBackupSettingsDiffCancelConfirmAndRepeat() throws {
        try requireFixture()
        launch(systemAppearance: true)
        func text(_ id: String, _ parts: String...) {
            let element = app.descendants(matching: .any)[id].firstMatch
            reach(element)
            for value in parts { XCTAssertTrue(element.label.contains(value), element.label) }
        }
        pick("PitchLabPrefs")
        text("files-source", pad ? "Web 同步备份" : "Web sync backup")
        XCTAssertFalse(app.staticTexts["files-name"].exists)
        text("files-setting-theme", pad ? "保持不变" : "Unchanged")
        text("files-setting-volume", "35%", "44%", pad ? "恢复后" : "After restore")
        text("files-level-increase", pad ? "调低" : "Lower")
        snapshot("LevelChange")
        text("files-setting-difficulty", pad ? "保持不变" : "Unchanged")
        text("files-setting-goal", "90%", "89%")
        text("files-effect", pad ? "只更新设置" : "Only settings")
        snapshot("SettingsOnly")
        tap("files-cancel")
        pick("PitchLabPrefs")
        text("files-setting-volume", "35%", "44%")
        tap("files-confirm")
        text("files-notice", pad ? "未新增训练记录" : "No rounds added")
        pick("PitchLabPrefs")
        text("files-setting-volume", "44%", pad ? "保持不变" : "Unchanged")
        XCTAssertFalse(app.descendants(matching: .any)["files-level-increase"].exists)
        text("files-effect", pad ? "无需恢复" : "Nothing to restore")
        reach(app.buttons["files-cancel"].firstMatch)
        XCTAssertFalse(confirm.exists)
        snapshot("NoChanges")
        tap("files-cancel")
    }

    func testFixedWebAssessmentUsesReviewedLocalArchive() throws {
        try requireFixture()
        launch()
        pick("PitchLabFixed")
        authorize()
        tap("files-confirm")
        XCTAssertTrue(app.staticTexts["files-notice"].waitForExistence(timeout: 8))
        app.terminate()
        app.launchArguments += ["-appearance", "system"]
        app.launch()
        tab("history", "History")
        XCTAssertFalse(app.buttons["fixed-evidence"].exists)
        tap("restored-history")
        tap("fixed-evidence")
        let group = app.descendants(matching: .any)["fixed-group"].firstMatch
        reach(group)
        XCTAssertTrue(group.label.contains("10 / 20"), group.label)
        XCTAssertTrue(group.label.contains("29.9%–70.1%"), group.label)
        XCTAssertTrue(group.label.contains(pad ? "网页 v1" : "Web v1"), group.label)
        snapshot("FixedEvidence")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8))
        app.activate()
        reach(app.buttons["fixed-evidence"].firstMatch)
        XCTAssertFalse(group.exists)
    }

    func testMixedWebRequiresSeparateRestoreAndExportDecisions() throws {
        try requireFixture()
        launch()
        pick("PitchLabMixed")
        XCTAssertTrue(app.staticTexts["files-new"].label.contains("6"))
        authorize()
        let effect = app.staticTexts["files-effect"].firstMatch
        reach(effect)
        XCTAssertTrue(effect.label.contains(pad ? "本机恢复的 Web 训练记录" : "Restored Web rounds"))
        snapshot("WebConsent")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["files-select"].waitForExistence(timeout: 10))
        XCTAssertFalse(confirm.exists)
        pick("PitchLabMixed")
        authorize()
        tap("files-confirm")
        XCTAssertTrue(app.staticTexts["files-notice"].waitForExistence(timeout: 8))
        tap("files-web")
        XCTAssertTrue(app.staticTexts["files-count"].label.contains("0"))
        tap("files-cancel")
        let include = app.switches["files-include"].firstMatch
        reach(include)
        let control = include.switches.firstMatch
        (control.exists ? control : include).tap()
        tap("files-web")
        XCTAssertTrue(app.staticTexts["files-count"].label.contains("6"))
        authorize()
        snapshot("WebExport")
        tap("files-cancel")
        pick("PitchLabMixed")
        XCTAssertTrue(app.staticTexts["files-new"].label.contains("0"))
        reach(app.buttons["files-cancel"].firstMatch)
        XCTAssertFalse(confirm.exists)
    }

    func testSummaryRestoreReopensAsImportedOnly() throws {
        try requireFixture()
        launch()
        pick("PitchLabApple")
        XCTAssertTrue(app.staticTexts["files-new"].label.contains("10"))
        XCTAssertTrue(app.staticTexts["files-source"].label.contains("Apple Files v2"))
        snapshot("AppleSummary")
        let effect = app.staticTexts["files-effect"].firstMatch
        reach(effect)
        XCTAssertTrue(effect.label.contains(pad ? "导入的 Apple 训练" : "Imported Apple rounds"))
        tap("files-confirm")
        XCTAssertTrue(app.staticTexts["files-notice"].waitForExistence(timeout: 8))
        app.terminate()
        app.launch()
        tab("history", "History")
        tap("files-library")
        tap("files-round")
        XCTAssertTrue(app.staticTexts["history-detail-summary-only"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.descendants(matching: .any)["history-detail-local-trial-1"].exists)
        snapshot("ImportedHistory")
    }

    func testOnlyConfirmedWebGroupInOneArchiveIsRemoved() throws {
        try requireFixture()
        launch()
        for (name, count) in [("PitchLabLegacy", "1"), ("PitchLabMixed", "6")] {
            pick(name)
            XCTAssertTrue(app.staticTexts["files-new"].label.contains(count))
            authorize()
            tap("files-confirm")
            XCTAssertTrue(app.staticTexts["files-notice"].waitForExistence(timeout: 8))
        }
        func reopen() {
            app.terminate()
            // The synthetic Web inputs set dark explicitly. Follow this
            // simulator's selected appearance for the clear interface.
            app.launchArguments = ["-language", pad ? "zh-Hans" : "en", "-appearance", "system"]
            app.launch()
            tab("settings", "Settings")
            openDataPrivacy(app)
            tap("clear-training")
        }
        func check(_ id: String, _ value: String) {
            let item = app.staticTexts["clear-count-" + id].firstMatch
            reach(item)
            XCTAssertEqual(item.label, value)
        }
        let preview = app.staticTexts["clear-selection"].firstMatch
        let choice = "clear-web-sessions-unassisted"
        let result = app.staticTexts["clear-result"]
        reopen()
        tap(choice)
        XCTAssertTrue(preview.waitForExistence(timeout: 6))
        check("scores", "1")
        check("trials", "3")
        snapshot("WebMatching")
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.buttons["clear-device-practice-answers"].waitForExistence(timeout: 10))
        XCTAssertFalse(preview.exists)
        tap(choice)
        tap("clear-confirm")
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        XCTAssertEqual(result.label, pad ? "已清除所选本机数据。" : "Selected local data cleared.")
        reopen()
        tap(choice)
        XCTAssertTrue(result.waitForExistence(timeout: 6))
        XCTAssertEqual(result.label, pad ? "此类别中没有符合条件的记录。" : "No matching records in this group.")
        XCTAssertFalse(app.buttons["clear-confirm"].exists)
        tap("clear-web-direction-practice")
        check("scores", "1")
        check("answers", "1")
        check("trials", "10")
        snapshot("WebLegacy")
        tap("clear-cancel")
        tap("clear-web-sessions-practice")
        check("answers", "1")
        check("trials", "10")
        snapshot("WebMixed")
        tap("clear-cancel")
        XCTAssertFalse(preview.exists)
    }

    func testVocalImportReviewReexportAndScopedClear() throws {
        try requireFixture()
        launch(systemAppearance: true)
        tap("vocal-files")
        let approve = app.buttons["voice-confirm"].firstMatch
        func consent() {
            let grant = app.switches["voice-grant"].firstMatch
            reach(grant)
            for _ in 0..<3 where !approve.exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(approve.exists)
            XCTAssertFalse(approve.isEnabled)
            reach(grant)
            let control = grant.switches.firstMatch
            (control.exists ? control : grant).tap()
            XCTAssertTrue(approve.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        }
        pick("PitchLabVocal", voice: true)
        XCTAssertTrue(app.staticTexts["voice-new"].label.contains("4"))
        snapshot("VoiceReview")
        consent()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 8) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.buttons["voice-choose"].waitForExistence(timeout: 10))
        XCTAssertFalse(approve.exists)
        pick("PitchLabVocal", voice: true)
        XCTAssertTrue(app.staticTexts["voice-new"].label.contains("4"))
        consent()
        tap("voice-confirm")
        XCTAssertTrue(app.staticTexts["voice-notice"].waitForExistence(timeout: 8))
        tap("voice-restored")
        XCTAssertTrue(app.staticTexts["voice-count"].label.contains("4"))
        consent()
        snapshot("VoiceExport")
        tap("voice-confirm")
        let save = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == %@ OR (elementType == %d AND label IN %@)",
            "DOCPicker.actionButton", XCUIElement.ElementType.button.rawValue, ["Save", "存储", "保存"] as NSArray
        )).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15))
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancel", "取消"] as NSArray)).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 8))
        func history() {
            app.terminate()
            app.launch()
            tab("history", "History")
            reach(app.buttons["vocal-imports"].firstMatch)
            XCTAssertFalse(app.buttons["vocal-reports"].exists)
            tap("vocal-imports")
            XCTAssertTrue(app.staticTexts["voice-provenance"].waitForExistence(timeout: 8))
        }
        history()
        let control = app.descendants(matching: .any)["restored-vocal-control"].firstMatch
        XCTAssertTrue(control.waitForExistence(timeout: 5))
        snapshot("VoiceImported")
        app.terminate()
        app.launch()
        tab("settings", "Settings")
        openDataPrivacy(app)
        tap("clear-training")
        tap("clear-restored-voice-control")
        XCTAssertTrue(app.staticTexts["clear-selection"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["clear-count-scores"].label, "1")
        tap("clear-confirm")
        XCTAssertTrue(app.staticTexts["clear-result"].waitForExistence(timeout: 8))
        history()
        XCTAssertTrue(app.descendants(matching: .any)["restored-vocal-guided"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(control.exists)
    }
}
#endif
