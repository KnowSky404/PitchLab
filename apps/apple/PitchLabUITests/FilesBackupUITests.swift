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
        let button = pad ? app.buttons[id] : app.tabBars.buttons[label]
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

    private func launch() {
        continueAfterFailure = false
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en"]
        app.launch()
        tab("settings", "Settings")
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

    private func pick(_ filename: String) {
        tap("files-select")
        let local = app.staticTexts[pad ? "On My iPad" : "On My iPhone"].firstMatch
        let item = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
        let browse = app.buttons["Browse"].firstMatch
        let browseTab = app.tabBars.buttons["Browse"].firstMatch
        XCTAssertTrue(app.descendants(matching: .any)["Cancel"].firstMatch.waitForExistence(timeout: 35))
        if !item.exists && !local.exists && browseTab.exists { browseTab.tap() }
        if !item.exists && !local.exists && browse.isHittable { browse.tap() }
        if !item.exists && local.waitForExistence(timeout: 3) && local.isHittable { local.tap() }
        XCTAssertTrue(item.waitForExistence(timeout: 8))
        let ready = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@ AND label CONTAINS %@",
                                                   filename + ".json,", "KB")).firstMatch
        XCTAssertTrue(ready.wait(for: \.isHittable, toEqual: true, timeout: 12))
        ready.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 1) && open.isHittable { open.tap() }
        XCTAssertTrue(item.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["files-new"].waitForExistence(timeout: 10))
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

    func testMixedWebRequiresSeparateRestoreAndExportDecisions() throws {
        try requireFixture()
        launch()
        pick("PitchLabMixed")
        XCTAssertTrue(app.staticTexts["files-new"].label.contains("6"))
        authorize()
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
        snapshot("AppleSummary")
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
}
#endif
