import XCTest
import UIKit

@MainActor
final class NavigationLayoutTests: XCTestCase {
    #if DEBUG && targetEnvironment(simulator)
    func testHomePathsEnglish() { checkHomePaths(english: true) }
    func testHomePathsChinese() { checkHomePaths(english: false) }

    private func checkHomePaths(english: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchEnvironment["PITCHLAB_SYNTHETIC_MONITOR"] = "tone"
        app.launchArguments = ["-language", english ? "en" : "zh-Hans", "-appearance", "system",
                               "--pitchlab-silent-direction=" + id, "--pitchlab-silent-comparison=" + id,
                               "--pitchlab-silent-listening=" + id, "--pitchlab-silent-gaps=" + id,
                               "--pitchlab-silent-rhythm=" + id]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 15))
        func capture(_ name: String) {
            let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            shot.name = name + (english ? "EN" : "ZH")
            shot.lifetime = .keepAlways
            add(shot)
        }
        let titles = [
            "adaptive": english ? "Adaptive pitch practice" : "自适应音高练习",
            "guided": english ? "Guided note identification" : "参考音辨音",
            "distance": english ? "Pitch distance practice" : "音高跨度练习",
            "intervals": english ? "Interval practice" : "音程辨认练习",
            "beat": english ? "Beat practice" : "节拍练习",
            "patterns": english ? "Rhythm patterns" : "节奏对比练习"
        ]
        func visit(_ linkID: String, _ destination: String) {
            let link = app.buttons[linkID].firstMatch
            XCTAssertTrue(link.waitForExistence(timeout: 5), linkID)
            func targetVisible() -> Bool {
                let nav = primaryTab(app, "home").frame
                let bar = app.navigationBars.firstMatch.frame
                let upper = max(bar.maxY, nav.midY < app.frame.midY ? nav.maxY : app.frame.minY)
                let lower = nav.midY > app.frame.midY ? nav.minY : app.frame.maxY
                return link.isHittable && link.frame.midY >= upper + 4 && link.frame.midY <= lower - 4
            }
            for _ in 0..<12 where !targetVisible() {
                if link.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(targetVisible(), linkID)
            XCTAssertGreaterThanOrEqual(link.frame.height, 44)
            if ["comparison", "monitor", "beat"].contains(linkID) { capture(linkID) }
            link.tap()
            let ready = app.descendants(matching: .any)[destination].firstMatch
            XCTAssertTrue(ready.waitForExistence(timeout: 8), destination)
            if let title = titles[linkID] {
                let heading = pad ? app.staticTexts[title].firstMatch : app.navigationBars[title]
                XCTAssertTrue(heading.waitForExistence(timeout: 5), title)
            }
            if linkID == "daily" {
                XCTAssertEqual(app.staticTexts["selected-note"].label, "A4")
                XCTAssertFalse(app.buttons["stop"].exists)
            }
            if destination == "vocal-start" {
                XCTAssertTrue(app.staticTexts["vocal-synthetic"].exists)
                XCTAssertEqual(app.descendants(matching: .any)["vocal-motion"].firstMatch.exists,
                               linkID == "vocal-control")
            }
            for stop in ["monitor-stop", "vocal-stop", "awaiting-answer"] {
                XCTAssertFalse(app.descendants(matching: .any)[stop].firstMatch.exists)
            }
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 6))
            back.tap()
            XCTAssertTrue(ready.waitForNonExistence(timeout: 6), destination)
            XCTAssertTrue(link.wait(for: \.isHittable, toEqual: true, timeout: 6), linkID)
        }
        capture("Home")
        XCTAssertTrue(app.buttons["home-direction"].isHittable)
        for id in ["comparison", "adaptive", "guided", "distance", "intervals", "monitor",
                   "vocal-control", "vocal-matching", "beat", "patterns"] {
            XCTAssertFalse(app.buttons[id].exists, "Do not duplicate the training directory on Home: " + id)
        }
        visit("home-direction", "start-round")
        visit("daily", "play")
        primaryTab(app, "training").tap()
        for (key, title) in [("training-listen", english ? "Listen" : "听音高"),
                             ("training-hum", english ? "Hum along" : "轻声哼唱"),
                             ("training-rhythm", english ? "Feel the beat" : "听节奏"),
                             ("training-tools", english ? "Free tools" : "自由工具")] {
            let heading = app.descendants(matching: .any)[key].firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 5), key)
            XCTAssertEqual(heading.label, title)
        }
        visit("direction", "start-round")
        for key in ["adaptive", "guided", "distance", "intervals"] { visit(key, "listen-start") }
        visit("comparison", "compare-start")
        visit("vocal-control", "vocal-start")
        visit("vocal-matching", "vocal-start")
        visit("beat", "listen-start")
        visit("patterns", "listen-start")
        visit("explorer", "play")
        visit("monitor", "monitor-start")
        primaryTab(app, "home").tap()
        XCTAssertFalse(app.buttons["monitor"].exists)
        primaryTab(app, "training").tap()
        XCTAssertTrue(app.buttons["monitor"].wait(for: \.isHittable, toEqual: true, timeout: 6))

    }

    func testAllListeningRoutesOpenAndReturnWithoutStarting() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let id = UUID().uuidString
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        app.launchArguments = ["-language", pad ? "zh-Hans" : "en", "-appearance", "system",
                               "--pitchlab-silent-direction=" + id, "--pitchlab-silent-comparison=" + id,
                               "--pitchlab-silent-listening=" + id, "--pitchlab-silent-gaps=" + id,
                               "--pitchlab-silent-rhythm=" + id]
        app.launch()
        XCTAssertTrue(app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 15))
        func tab(_ id: String, _ title: String) {
            let button = primaryTab(app, id)
            XCTAssertTrue(button.isHittable)
            button.tap()
        }
        func visit(_ id: String, _ destination: String) {
            let link = app.buttons[id].firstMatch
            for _ in 0..<8 where !link.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(link.isHittable, id)
            link.tap()
            let action = app.descendants(matching: .any)[destination].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 8), destination)
            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.wait(for: \.isHittable, toEqual: true, timeout: 6))
            back.tap()
            XCTAssertTrue(link.waitForExistence(timeout: 6), id)
            XCTAssertTrue(action.waitForNonExistence(timeout: 6), id)
        }
        tab("training", "Training")
        visit("comparison", "compare-start")
        for id in ["adaptive", "guided", "distance", "intervals", "beat", "patterns"] {
            visit(id, "listen-start")
        }
        tab("history", "History")
        visit("comparison-files", "records-grant")
    }
    #endif

    func testNativeNavigationPlacementAndRotation() {
        continueAfterFailure = false
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["home-direction"].waitForExistence(timeout: 10))
        let tabs = ["home", "training", "history", "settings"].map { primaryTab(app, $0) }
        XCTAssertTrue(tabs.allSatisfy(\.isHittable))
        XCTAssertEqual(app.tabBars.firstMatch.exists, !pad)
        assertTabs(tabs, in: app, top: pad)
        for (tab, label) in zip(tabs, ["Home", "Training", "History", "Settings"]) {
            XCTAssertEqual(tab.label, label)
        }
        XCTAssertTrue(tabs[0].isSelected)
        if pad {
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            capture("iPadLandscapeTopTabs")
            tabs[1].tap()
            let explorer = app.buttons["explorer"]
            XCTAssertTrue(explorer.waitForExistence(timeout: 5))
            for _ in 0..<8 where !explorer.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(explorer.isHittable)
            explorer.tap()
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
            XCTAssertTrue(tabs[1].isSelected)
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
            XCTAssertLessThan(app.frame.width, app.frame.height)
            // A regular-width portrait iPad remains a wide workspace.
            assertTabs(tabs, in: app, top: true)
            XCTAssertTrue(tabs[1].isSelected)
            XCTAssertFalse(app.tabBars.firstMatch.exists)
            capture("iPadPortraitRetainedNavigation")
        } else {
            XCTAssertEqual(app.tabBars.firstMatch.buttons.count, 4)
            capture("iPhoneBottomTabs")
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            // UIKit may report its pre-transition presentation frame briefly.
            // Capture actual rotated UI and wait for the post-rotation bar.
            let landscapeBar = app.tabBars.firstMatch
            XCTAssertTrue(landscapeBar.waitForExistence(timeout: 5))
            let bottom = NSPredicate { _, _ in
                tabs.allSatisfy { $0.isHittable && $0.frame.midY > app.frame.height * 0.70 }
            }
            let positioned = XCTNSPredicateExpectation(predicate: bottom, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [positioned], timeout: 5), .completed)
            // The UIKit system bar uses 36pt AX item frames in compact
            // landscape. Do not replace or resize the platform control;
            // verify every actual destination via its real tap instead.
            assertTabs(tabs, in: app, top: false, minHeight: 36)
            XCTAssertTrue(tabs[0].isSelected)
            XCTAssertTrue(app.buttons["home-direction"].exists)
            capture("iPhoneLandscapeBottomTabs")
            for tab in [tabs[1], tabs[2], tabs[3], tabs[0]] {
                XCTAssertTrue(tab.isHittable)
                tab.tap()
                XCTAssertTrue(tab.isSelected)
            }
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(tabs[0].isSelected)
        }

    }

    func testDesignSurfacesAcrossPrimaryTabs() {
        continueAfterFailure = false
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launch()
        func select(_ id: String, _ label: String) {
            let button = primaryTab(app, id)
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
        XCTAssertTrue(app.buttons["home-direction"].waitForExistence(timeout: 10))
        capture("DesignHome")
        select("training", "Training")
        XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
        capture("DesignTraining")
        for _ in 0..<8 where !app.buttons["explorer"].isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["explorer"].isHittable)
        app.buttons["explorer"].tap()
        XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
        capture("DesignExplorer")
        select("history", "History")
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 5))
        capture("DesignHistory")
        select("settings", "Settings")
        capture("DesignSettings")
        openDataPrivacy(app)
        let manual = app.buttons["manual-sync"].firstMatch
        for _ in 0..<3 where !manual.isHittable { app.swipeUp() }
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        XCTAssertTrue(manual.isHittable)
        capture("DesignDataPrivacy")
        if pad {
            app.swipeUp()
            let tabs = ["home", "training", "history", "settings"].map { primaryTab(app, $0) }
            XCTAssertTrue(tabs.allSatisfy(\.isHittable))
            assertTabs(tabs, in: app, top: true)
            capture("DesignSettingsScrolled")
        }
    }

    func testAppearancePersistsAcrossRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        func select(_ id: String, _ label: String) {
            let tab = primaryTab(app, id)
            XCTAssertTrue(tab.waitForExistence(timeout: 8))
            tab.tap()
        }
        func choose(_ value: String) {
            let picker = app.buttons["appearance"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            app.buttons[value].firstMatch.tap()
            XCTAssertTrue(picker.value as? String == value || picker.label.contains(value))
        }
        app.launch()
        select("settings", "Settings")
        choose("Dark")
        select("home", "Home")
        capture("AppearanceDarkHome")
        app.terminate()
        app.launch()
        select("settings", "Settings")
        let picker = app.buttons["appearance"]
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertTrue(picker.value as? String == "Dark" || picker.label.contains("Dark"))
        choose("Light")
        select("home", "Home")
        capture("AppearanceLightHome")
        select("settings", "Settings")
        choose("Match system")
    }

    #if DEBUG && targetEnvironment(simulator)
    func testA1LanguageSwitchRetainsTrainingDestination() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["--pitchlab-silent-direction=" + session]
        app.launch()
        XCTAssertTrue(app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10))
        let training = primaryTab(app, "training")
        XCTAssertTrue(training.waitForExistence(timeout: 10))
        training.tap()
        let entry = app.buttons["explorer"]
        for _ in 0..<10 where !entry.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(entry.isHittable)
        entry.tap()
        let note = app.staticTexts["selected-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        // Octave selection preserves a distinctive view state without
        // pressing a piano key, which intentionally starts playback.
        let higherOctave = app.buttons["octave-up"]
        for _ in 0..<4 where !higherOctave.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(higherOctave.isHittable)
        higherOctave.tap()
        XCTAssertEqual(note.label, "C5")
        XCTAssertFalse(app.buttons["stop"].exists)
        let settings = primaryTab(app, "settings")
        settings.tap()
        let startedEnglish = settings.label == "Settings"
        let choice = app.buttons[startedEnglish ? "简体中文" : "English"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 6))
        choice.tap()
        let newSettingsTitle = startedEnglish ? "设置" : "Settings"
        XCTAssertTrue(settings.wait(for: \.label, toEqual: newSettingsTitle, timeout: 6))
        XCTAssertTrue(settings.isSelected)
        XCTAssertTrue(app.navigationBars[newSettingsTitle].waitForExistence(timeout: 6))
        let picker = app.buttons["appearance"]
        for _ in 0..<5 where !picker.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(picker.isHittable)
        let dark = startedEnglish ? "深色" : "Dark"
        let light = startedEnglish ? "浅色" : "Light"
        let chosen = picker.label.contains(dark) ? light : dark
        picker.tap()
        app.buttons[chosen].firstMatch.tap()
        XCTAssertTrue(picker.label.contains(chosen))
        training.tap()
        XCTAssertTrue(note.waitForExistence(timeout: 6))
        XCTAssertEqual(note.label, "C5")
        XCTAssertFalse(app.buttons["stop"].exists)
        settings.tap()
        for _ in 0..<5 where !picker.isHittable { app.swipeUp(velocity: .slow) }
        picker.tap()
        app.buttons[startedEnglish ? "跟随系统" : "Match system"].firstMatch.tap()
        let originalLanguage = app.buttons[startedEnglish ? "English" : "简体中文"].firstMatch
        for _ in 0..<5 where !originalLanguage.isHittable { app.swipeDown(velocity: .slow) }
        originalLanguage.tap()
    }
    #endif

    func testA1AppearanceLanguageAndAccessibility() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = pad ? .landscapeLeft : .portrait
        for (language, appearance) in [("zh-Hans", "dark"), ("en", "light")] {
            app.launchArguments = ["-language", language, "-appearance", appearance,
                                   "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
            app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
            app.launch()
            let tabs = ["home", "training", "history", "settings"].map { primaryTab(app, $0) }
            XCTAssertTrue(app.buttons["home-direction"].waitForExistence(timeout: 10))
            XCTAssertTrue(tabs.allSatisfy(\.isHittable))
            let expected = language == "en" ? ["Home", "Training", "History", "Settings"] : ["首页", "训练", "记录", "设置"]
            for (tab, label) in zip(tabs, expected) { XCTAssertEqual(tab.label, label) }
            assertTabs(tabs, in: app, top: pad)
            capture("A1MaxTextHome-" + language)
            let records = app.buttons["home-history"]
            for _ in 0..<10 where !records.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(records.isHittable)
            records.tap()
            XCTAssertTrue(tabs[2].isSelected)
            tabs[1].tap()
            XCTAssertTrue(app.buttons["direction"].waitForExistence(timeout: 6))
            capture("A1MaxTextTraining-" + language)
            // Largest text can scroll, but the last module still has an
            // actionable row and does not overlap the fixed navigation.
            let monitor = app.buttons["monitor"]
            for _ in 0..<15 where !monitor.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(monitor.isHittable)
            XCTAssertGreaterThanOrEqual(monitor.frame.height, 44)
            XCTAssertTrue(tabs[1].isSelected)
            app.terminate()
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    /// Seed four distinct v1 local score files into the temporary data
    /// directory of this disposable simulator before running this test.
    func testA1OlderAssessmentIsSeparateFromThreeRecentRows() throws {
        continueAfterFailure = false
        let original = XCUIDevice.shared.orientation
        defer { XCUIDevice.shared.orientation = original }
        XCUIDevice.shared.orientation = .portrait
        let supplied = ProcessInfo.processInfo.environment["PITCHLAB_A1_FIXTURE_ID"]
        try XCTSkipUnless(supplied != nil, "Requires four synthetic local score files on an isolated simulator")
        let fixture = try XCTUnwrap(supplied)
        _ = try XCTUnwrap(UUID(uuidString: fixture))
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en", "-appearance", "light"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = fixture
        app.launch()
        defer { app.terminate() }
        let recent = app.descendants(matching: .any).matching(identifier: "recent-session")
        XCTAssertTrue(recent.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(recent.count, 3)
        XCTAssertFalse(app.descendants(matching: .any)["recent-assessment"].firstMatch.exists)
        let overview = app.buttons["latest-assessment-overview"]
        for _ in 0..<10 where !overview.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(overview.isHittable)
        overview.tap()
        let expanded = NSPredicate(format: "value == %@", "Expanded")
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: expanded, object: overview)], timeout: 5), .completed)
        let assessment = app.descendants(matching: .any)["recent-assessment"].firstMatch
        XCTAssertTrue(assessment.waitForExistence(timeout: 5))
        XCTAssertTrue(assessment.label.contains("8 of 20 correct"))
        XCTAssertEqual(recent.count, 3)
        capture("A1OlderAssessment")
        let history = app.buttons["home-history"]
        for _ in 0..<8 where !history.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(history.isHittable)
        history.tap()
        XCTAssertTrue(primaryTab(app, "history").isSelected)
    }
    #endif

    private func assertTabs(_ tabs: [XCUIElement], in app: XCUIApplication, top: Bool, minHeight: CGFloat = 44) {
        let frames = tabs.map(\.frame)
        let averageY = frames.map(\.midY).reduce(0, +) / CGFloat(frames.count)
        if top { XCTAssertLessThan(averageY, app.frame.minY + app.frame.height * 0.25) }
        else { XCTAssertGreaterThan(averageY, app.frame.minY + app.frame.height * 0.75) }
        for frame in frames {
            XCTAssertEqual(frame.midY, averageY, accuracy: 4)
            XCTAssertGreaterThanOrEqual(frame.height, minHeight)
            XCTAssertGreaterThanOrEqual(frame.width, 44)
        }
        let extent = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
        XCTAssertEqual(extent.midX, app.frame.midX, accuracy: 16)
        XCTAssertEqual(frames.map(\.midX), frames.map(\.midX).sorted())
    }

    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
