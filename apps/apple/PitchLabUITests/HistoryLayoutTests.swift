#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class HistoryLayoutTests: XCTestCase {
    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tab(_ id: String, app: XCUIApplication) {
        let item = primaryTab(app, id)
        XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 8), id)
        item.tap()
    }

    private func reveal(_ item: XCUIElement, app: XCUIApplication, towardBottom: Bool = true) {
        func visible() -> Bool {
            guard item.isHittable else { return false }
            let nav = app.navigationBars.firstMatch.frame
            let home = primaryTab(app, "home")
            let lower = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
            return item.frame.midY >= nav.maxY + 4 && item.frame.midY <= lower - 4
        }
        for _ in 0..<30 where !visible() {
            if item.exists {
                if item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            } else if towardBottom { app.swipeUp(velocity: .slow) }
            else { app.swipeDown(velocity: .slow) }
        }
        XCTAssertTrue(visible(), item.identifier)
    }

    /// A fresh, disposable simulator is preseeded with twelve distinct v1
    /// local score files. Score identity is observed through the ordinary UI.
    func testA4HistoryRecordsFirstFilterAndScrollRetained() throws {
        continueAfterFailure = false
        let raw = ProcessInfo.processInfo.environment["PITCHLAB_A4_HISTORY_FIXTURE"]
        try XCTSkipUnless(raw != nil, "Requires synthetic local score files")
        let fixture = try XCTUnwrap(raw)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        // The launch-argument UserDefaults domain can pin the locale. Use
        // the real Settings interaction so language is genuinely mutable.
        app.launchArguments = ["-appearance", "light"]
        app.launch()
        defer { app.terminate() }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        tab("settings", app: app)
        let english = app.segmentedControls["language"].buttons["English"]
        XCTAssertTrue(english.wait(for: \.isHittable, toEqual: true, timeout: 5))
        if !english.isSelected { english.tap() }
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        XCTAssertTrue(primaryTab(app, "history").wait(for: \.label, toEqual: "History", timeout: 5))
        tab("history", app: app)
        let filters = app.buttons["history-filters"]
        let first = app.descendants(matching: .any)["history-practice"].firstMatch
        let comparison = app.buttons["comparison-files"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 6))
        XCTAssertTrue(first.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertTrue(first.label.contains("9 / 10"))
        XCTAssertEqual(filters.value as? String, "Collapsed")
        if comparison.isHittable { XCTAssertGreaterThan(comparison.frame.minY, first.frame.maxY) }
        capture("A4-History-RecordsFirst")

        filters.tap()
        XCTAssertEqual(filters.value as? String, "Expanded")
        let mode = app.descendants(matching: .any)["history-mode-filter"].firstMatch
        reveal(mode, app: app)
        mode.tap()
        let practice = app.buttons["Practice"].firstMatch
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        practice.tap()
        let target = app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier == %@ AND label CONTAINS %@", "history-practice", "3 / 10")).firstMatch
        reveal(target, app: app)
        XCTAssertTrue(target.label.contains("700"))
        let before = target.frame
        capture("A4-History-ScrolledFiltered")
        target.tap()
        let score = app.descendants(matching: .any)["history-detail-score"].firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 6))
        XCTAssertTrue((score.label + " " + (score.value as? String ?? "")).contains("3 / 10"))
        XCTAssertTrue(app.staticTexts["history-detail-summary-only"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["history-detail-local-trial-1"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(target.wait(for: \.isHittable, toEqual: true, timeout: 6))
        XCTAssertEqual(target.frame.midY, before.midY, accuracy: 24)
        capture("A4-History-ReturnedPosition")
        reveal(filters, app: app, towardBottom: false)
        XCTAssertEqual(filters.value as? String, "Expanded")
        reveal(mode, app: app)
        XCTAssertTrue(mode.label.contains("Practice"))
        // Keep the same filter/row while the retained detail itself changes language.
        reveal(target, app: app)
        target.tap()
        func changeLanguage(_ chinese: Bool) {
            tab("settings", app: app)
            let choice = app.segmentedControls["language"].buttons[chinese ? "简体中文" : "English"]
            XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 5))
            choice.tap()
            XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 5))
            XCTAssertTrue(app.navigationBars[chinese ? "设置" : "Settings"].waitForExistence(timeout: 5))
            XCTAssertTrue(primaryTab(app, "history").wait(for: \.label, toEqual: chinese ? "记录" : "History", timeout: 5))
            tab("history", app: app)
            XCTAssertTrue(score.waitForExistence(timeout: 6))
            XCTAssertTrue(app.staticTexts[chinese ? "模式" : "Mode"].waitForExistence(timeout: 5))
            XCTAssertTrue((score.label + " " + (score.value as? String ?? "")).contains("3 / 10"))
            let title = chinese ? "训练详情" : "Round details"
            let heading = pad ? app.staticTexts["history-detail-heading"] : app.navigationBars[title]
            XCTAssertTrue(heading.waitForExistence(timeout: 5), title)
            if pad { XCTAssertEqual(heading.label, title) }
            capture(chinese ? "A4-History-Detail-ZH" : "A4-History-Detail-EN")
        }
        changeLanguage(true)
        changeLanguage(false)
        app.navigationBars.buttons.firstMatch.tap()
        reveal(filters, app: app, towardBottom: false)
        XCTAssertEqual(filters.value as? String, "Expanded")
        reveal(mode, app: app)
        XCTAssertTrue(mode.label.contains("Practice"))
        reveal(filters, app: app, towardBottom: false)
        filters.tap()
        XCTAssertTrue(app.buttons["history-filter-reset"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].exists)
        let export = app.buttons["history-export-csv"]
        reveal(export, app: app)
        XCTAssertTrue(export.label.contains("filtered"))
        reveal(comparison, app: app)
        XCTAssertFalse(app.buttons["fixed-evidence"].exists)
        capture("A4-History-FilteredTools")
        reveal(filters, app: app, towardBottom: false)
        app.buttons["history-filter-reset"].tap()
        XCTAssertTrue(first.waitForExistence(timeout: 6))
        XCTAssertTrue(first.label.contains("9 / 10"))
    }

    func testA4IPadHistoryRotationRetainsFilter() throws {
        continueAfterFailure = false
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad rotation only")
        let raw = ProcessInfo.processInfo.environment["PITCHLAB_A4_HISTORY_FIXTURE"]
        try XCTSkipUnless(raw != nil, "Requires synthetic local score files")
        let fixture = try XCTUnwrap(raw)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        app.launchArguments = ["-language", "en", "-appearance", "light"]
        app.launch()
        defer { app.terminate() }
        tab("history", app: app)
        let filters = app.buttons["history-filters"]
        let mode = app.descendants(matching: .any)["history-mode-filter"].firstMatch
        XCTAssertTrue(filters.waitForExistence(timeout: 6))
        filters.tap()
        reveal(mode, app: app)
        mode.tap()
        app.buttons["Practice"].firstMatch.tap()
        XCTAssertTrue(mode.label.contains("Practice"))
        capture("A4-History-iPad-Landscape")
        func rotate(_ orientation: UIDeviceOrientation, portrait: Bool) {
            XCUIDevice.shared.orientation = orientation
            let predicate = NSPredicate { _, _ in
                portrait ? app.frame.height > app.frame.width : app.frame.width > app.frame.height
            }
            XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: nil)], timeout: 8), .completed)
        }
        rotate(.portrait, portrait: true)
        reveal(filters, app: app, towardBottom: false)
        XCTAssertEqual(filters.value as? String, "Expanded")
        reveal(mode, app: app)
        XCTAssertTrue(mode.label.contains("Practice"))
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].exists)
        capture("A4-History-iPad-Portrait")
        let target = app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier == %@ AND label CONTAINS %@", "history-practice", "3 / 10")).firstMatch
        reveal(target, app: app)
        target.tap()
        let score = app.descendants(matching: .any)["history-detail-score"].firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 6))
        rotate(.landscapeLeft, portrait: false)
        XCTAssertTrue(score.waitForExistence(timeout: 6))
        XCTAssertTrue((score.label + " " + (score.value as? String ?? "")).contains("3 / 10"))
        capture("A4-History-iPad-Detail-Rotated")
        app.navigationBars.buttons.firstMatch.tap()
        let list = app.collectionViews.firstMatch
        XCTAssertTrue(list.waitForExistence(timeout: 6))
        XCTAssertTrue(target.waitForExistence(timeout: 6))
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].exists)
        capture("A4-History-iPad-ReturnedFiltered")
        // The returned landscape List may retain its offset below the first
        // filter. Scroll the actual collection, starting on its content
        // rather than on an embedded date picker or the app-wide chrome.
        for _ in 0..<8 where !filters.isHittable {
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.36))
            let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.82))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(filters.wait(for: \.isHittable, toEqual: true, timeout: 5))
        XCTAssertEqual(filters.value as? String, "Expanded")
        reveal(mode, app: app)
        XCTAssertTrue(mode.label.contains("Practice"))
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].exists)
        capture("A4-History-iPad-ReturnedFilterControl")
    }

    func testA4HistoryLargestChineseRecordsAndFilters() throws {
        continueAfterFailure = false
        let raw = ProcessInfo.processInfo.environment["PITCHLAB_A4_HISTORY_FIXTURE"]
        try XCTSkipUnless(raw != nil, "Requires synthetic local score files")
        let fixture = try XCTUnwrap(raw)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        app.launchArguments = ["-language", "zh-Hans", "-appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { app.terminate() }
        tab("history", app: app)
        let filters = app.buttons["history-filters"]
        reveal(filters, app: app)
        XCTAssertGreaterThanOrEqual(filters.frame.height, 44)
        let first = app.descendants(matching: .any)["history-practice"].firstMatch
        reveal(first, app: app)
        XCTAssertGreaterThanOrEqual(first.frame.height, 44)
        XCTAssertTrue(first.label.contains("9 / 10"))
        capture("A4-History-Largest-Records")
        reveal(filters, app: app, towardBottom: false)
        filters.tap()
        let mode = app.descendants(matching: .any)["history-mode-filter"].firstMatch
        reveal(mode, app: app)
        mode.tap()
        let practice = app.buttons["练习"].firstMatch
        XCTAssertTrue(practice.waitForExistence(timeout: 5))
        practice.tap()
        reveal(filters, app: app, towardBottom: false)
        filters.tap()
        let target = app.descendants(matching: .any).matching(NSPredicate(format:
            "identifier == %@ AND label CONTAINS %@", "history-practice", "3 / 10")).firstMatch
        reveal(target, app: app)
        XCTAssertGreaterThanOrEqual(target.frame.height, 44)
        capture("A4-History-Largest-Filtered")
        reveal(app.buttons["history-export-csv"], app: app)
        XCTAssertFalse(app.descendants(matching: .any)["history-assessment"].exists)
    }

    func testA4EmptyHistoryKeepsComparisonAccessible() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchArguments = ["-language", "zh-Hans", "-appearance", "dark",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        defer { app.terminate() }
        tab("history", app: app)
        let empty = app.staticTexts["还没有训练记录"]
        XCTAssertTrue(empty.waitForExistence(timeout: 6))
        XCTAssertFalse(app.buttons["history-filters"].exists)
        capture("A4-History-Empty-Largest")
        let comparison = app.buttons["comparison-files"].firstMatch
        reveal(comparison, app: app)
        XCTAssertGreaterThanOrEqual(comparison.frame.height, 44)
        comparison.tap()
        let grant = app.switches["records-grant"]
        reveal(grant, app: app)
        let read = app.buttons["records-read"]
        for _ in 0..<5 where !read.exists { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(read.exists)
        XCTAssertFalse(read.isEnabled)
        capture("A4-History-Comparison-Consent")
    }

    private func corruptArchive(_ key: String, warning message: String, missingRoute: String) throws {
        continueAfterFailure = false
        let raw = ProcessInfo.processInfo.environment[key]
        try XCTSkipUnless(raw != nil, "Requires an intentionally corrupt synthetic archive")
        let fixture = try XCTUnwrap(raw)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        app.launchArguments = ["-language", "en", "-appearance", "light"]
        app.launch()
        defer { app.terminate() }
        tab("history", app: app)
        let warning = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", message)).firstMatch
        XCTAssertTrue(warning.wait(for: \.isHittable, toEqual: true, timeout: 8))
        capture("A4-History-" + missingRoute + "-IntegrityWarning")
        XCTAssertFalse(app.staticTexts["No sessions yet"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["history-practice"].exists)
        reveal(app.buttons["comparison-files"].firstMatch, app: app)
        XCTAssertFalse(app.buttons[missingRoute].exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        XCTAssertFalse(app.staticTexts["No sessions yet"].exists)
    }

    func testA4CorruptImportedAppleWarningPrecedesEmptyState() throws {
        try corruptArchive("PITCHLAB_A4_CORRUPT_APPLE_FIXTURE",
                           warning: "Imported Apple rounds could not be verified. Keep your file.",
                           missingRoute: "files-library")
    }

    func testA4CorruptRestoredVocalWarningPrecedesEmptyState() throws {
        try corruptArchive("PITCHLAB_A4_CORRUPT_VOCAL_FIXTURE",
                           warning: "Restored vocal summaries cannot be verified. Keep the original backup.",
                           missingRoute: "vocal-imports")
    }

    func testA4CorruptHistoryWarningPrecedesEmptyState() throws {
        continueAfterFailure = false
        let raw = ProcessInfo.processInfo.environment["PITCHLAB_A4_CORRUPT_HISTORY_FIXTURE"]
        try XCTSkipUnless(raw != nil, "Requires one intentionally corrupt synthetic local score")
        let fixture = try XCTUnwrap(raw)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let app = XCUIApplication()
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        app.launchArguments = ["-language", "en", "-appearance", "light"]
        app.launch()
        defer { app.terminate() }
        tab("history", app: app)
        let warning = app.descendants(matching: .any).matching(NSPredicate(format:
            "label CONTAINS %@", "Local history could not be read or saved.")).firstMatch
        XCTAssertTrue(warning.wait(for: \.isHittable, toEqual: true, timeout: 8))
        XCTAssertFalse(app.staticTexts["No sessions yet"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["history-practice"].exists)
        capture("A4-History-IntegrityWarning")
        reveal(app.buttons["comparison-files"].firstMatch, app: app)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
    }
}
#endif
