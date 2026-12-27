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
            for _ in 0..<12 where !link.isHittable {
                if link.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(link.isHittable, linkID)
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
        let first = app.buttons["home-direction"]
        XCTAssertLessThan(first.frame.midY, app.buttons["daily"].frame.midY)
        for (key, title) in [("home-listen", english ? "Listen" : "听音高"),
                             ("home-hum", english ? "Hum along" : "轻声哼唱"),
                             ("home-rhythm", english ? "Feel the beat" : "听节奏")] {
            XCTAssertEqual(app.descendants(matching: .any)[key].firstMatch.label, title)
        }
        let hint = app.staticTexts["home-hum-hint"]
        XCTAssertTrue(hint.label.contains(english ? "Start the mic only when ready." : "准备好再开启麦克风。"))
        // At the tested default and accessibility-large sizes this copy needs multiple lines.
        XCTAssertGreaterThan(hint.frame.height, UIFont.preferredFont(forTextStyle: .subheadline).lineHeight)
        visit("home-direction", "start-round")
        visit("daily", "play")
        visit("comparison", "compare-start")
        for key in ["adaptive", "guided", "distance", "intervals"] { visit(key, "listen-start") }
        visit("monitor", "monitor-start")
        visit("vocal-control", "vocal-start")
        visit("vocal-matching", "vocal-start")
        visit("beat", "listen-start")
        visit("patterns", "listen-start")
        let training = pad ? app.buttons["training"] : app.tabBars.buttons[english ? "Training" : "训练"]
        training.tap()
        XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
        let home = pad ? app.buttons["home"] : app.tabBars.buttons[english ? "Home" : "首页"]
        home.tap()
        XCTAssertTrue(app.buttons["patterns"].wait(for: \.isHittable, toEqual: true, timeout: 6))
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
            let button = pad ? app.buttons[id] : app.tabBars.buttons[title]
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
        XCTAssertTrue(app.buttons["daily"].waitForExistence(timeout: 10))
        if pad {
            let topTabs = ["home", "training", "history", "settings"].map { app.buttons[$0] }
            XCTAssertTrue(topTabs.allSatisfy(\.isHittable))
            XCTAssertFalse(app.tabBars.firstMatch.exists)
            XCTAssertGreaterThan(app.frame.width, app.frame.height)
            assertTopTabs(topTabs, in: app)
            capture("iPadLandscapeTopTabs")
            topTabs[1].tap()
            XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
            app.buttons["explorer"].tap()
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
            XCTAssertLessThan(app.frame.width, app.frame.height)
            assertTopTabs(topTabs, in: app)
            XCTAssertFalse(app.tabBars.firstMatch.exists)
            capture("iPadPortraitRetainedNavigation")
        } else {
            let bottom = app.tabBars.firstMatch
            XCTAssertTrue(bottom.waitForExistence(timeout: 5))
            XCTAssertGreaterThan(bottom.frame.midY, app.frame.midY)
            XCTAssertEqual(bottom.buttons.count, 4)
            XCTAssertFalse(app.buttons["training"].exists)
            capture("iPhoneBottomTabs")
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
            let button = pad ? app.buttons[id] : app.tabBars.buttons[label]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }
        XCTAssertTrue(app.buttons["daily"].waitForExistence(timeout: 10))
        capture("DesignHome")
        select("training", "Training")
        XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
        capture("DesignTraining")
        app.buttons["explorer"].tap()
        XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
        capture("DesignExplorer")
        select("history", "History")
        XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 5))
        capture("DesignHistory")
        select("settings", "Settings")
        let manual = app.buttons["manual-sync"].firstMatch
        for _ in 0..<3 where !manual.isHittable { app.swipeUp() }
        XCTAssertTrue(manual.waitForExistence(timeout: 5))
        XCTAssertTrue(manual.isHittable)
        capture("DesignSettings")
        if pad {
            app.swipeUp()
            let tabs = ["home", "training", "history", "settings"].map { app.buttons[$0] }
            XCTAssertTrue(tabs.allSatisfy(\.isHittable))
            assertTopTabs(tabs, in: app)
            capture("DesignSettingsScrolled")
        }
    }

    func testAppearancePersistsAcrossRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func select(_ id: String, _ label: String) {
            let tab = pad ? app.buttons[id] : app.tabBars.buttons[label]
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

    private func assertTopTabs(_ tabs: [XCUIElement], in app: XCUIApplication) {
        let frames = tabs.map(\.frame)
        let averageY = frames.map(\.midY).reduce(0, +) / CGFloat(frames.count)
        XCTAssertLessThan(averageY, app.frame.minY + app.frame.height * 0.25)
        for frame in frames {
            XCTAssertEqual(frame.midY, averageY, accuracy: 4)
            XCTAssertGreaterThanOrEqual(frame.height, 44)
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
