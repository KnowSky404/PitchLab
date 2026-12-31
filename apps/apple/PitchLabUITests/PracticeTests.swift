import XCTest

@MainActor
final class PracticeTests: XCTestCase {
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }

    func testSolfegePreferenceShowsAndHidesExplorerLabels() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        func section(_ id: String, _ label: String) {
            let item = primaryTab(app, id)
            XCTAssertTrue(item.waitForExistence(timeout: 8))
            item.tap()
        }
        func showExplorer() {
            section("training", "Training")
            if !app.staticTexts["selected-note"].exists {
                let explorer = app.buttons["explorer"]
                for _ in 0..<10 where !explorer.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(explorer.isHittable)
                explorer.tap()
            }
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
        }
        let toggle = app.switches["show-solfege"]
        func setSolfege(_ enabled: Bool) {
            XCTAssertTrue(toggle.waitForExistence(timeout: 5))
            let value = enabled ? "1" : "0"
            if toggle.value as? String != value {
                // SwiftUI reports the entire labeled row as a switch. Touch its
                // trailing visual control, not the center of the label row.
                toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
            }
            XCTAssertEqual(toggle.value as? String, value)
        }
        let note = app.buttons["note-60"]
        let syllable = app.staticTexts["selected-solfege"]
        app.launch()
        section("settings", "Settings")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        setSolfege(true)
        showExplorer()
        XCTAssertEqual(syllable.label, "Do")
        XCTAssertEqual(note.label, "C4, Do")
        section("settings", "Settings")
        setSolfege(false)
        showExplorer()
        XCTAssertFalse(syllable.exists)
        XCTAssertEqual(note.label, "C4")
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C4")
        app.terminate()
        app.launch()
        section("settings", "Settings")
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
        setSolfege(true)
    }

    #if DEBUG && targetEnvironment(simulator)
    func testA3ExplorerManualPlaybackAtLargestText() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", "zh-Hans", "-appearance", "dark", "-solfege", "YES",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
                               "--pitchlab-silent-direction=" + session, "--pitchlab-wait-for-stop=" + session]
        app.launch()
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
            return XCTFail("Missing silent playback marker")
        }
        let home = primaryTab(app, "home")
        let training = primaryTab(app, "training")
        XCTAssertTrue(training.waitForExistence(timeout: 5))
        training.tap()
        func reach(_ item: XCUIElement) {
            func visible() -> Bool {
                guard item.isHittable else { return false }
                let bottom = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
                return item.frame.midY < bottom - 4
            }
            for _ in 0..<30 where !visible() {
                if item.exists && item.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(visible(), item.identifier)
        }
        let link = app.buttons["explorer"]
        reach(link)
        link.tap()
        let selected = app.staticTexts["selected-note"]
        let play = app.buttons["play"]
        let stop = app.buttons["stop"]
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        XCTAssertEqual(selected.label, "C4")
        XCTAssertFalse(stop.exists)
        XCTAssertTrue(home.exists)
        reach(play)
        XCTAssertGreaterThanOrEqual(play.frame.height, 44)
        capture("A3-Explorer-Largest-Idle")
        play.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        XCTAssertTrue(stop.isHittable)
        XCTAssertGreaterThanOrEqual(stop.frame.height, 44)
        XCTAssertTrue(home.exists)
        capture("A3-Explorer-Largest-Stop")
        stop.tap()
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        let key = app.buttons["note-61"]
        reach(key)
        XCTAssertGreaterThanOrEqual(key.frame.height, 44)
        key.tap()
        XCTAssertTrue(selected.wait(for: \.label, toEqual: "C♯4", timeout: 4))
        XCTAssertTrue(stop.waitForExistence(timeout: 4))
        home.tap()
        training.tap()
        if link.isHittable { link.tap() }
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertFalse(stop.exists)
        XCTAssertTrue(home.exists)
        XCTAssertFalse(app.descendants(matching: .any)["playback-error"].exists)
    }

    func testSilentExplorerStartingNotes() {
        continueAfterFailure = false
        for language in ["en", "zh-Hans"] {
            let app = XCUIApplication()
            let session = UUID().uuidString
            app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
            app.launchArguments = ["-language", language, "-appearance", language == "zh-Hans" ? "dark" : "light", "-solfege", "YES", "--pitchlab-silent-direction=" + session,
                                   "--pitchlab-wait-for-stop=" + session]
            app.launch()
            defer { app.terminate() }
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                return XCTFail("Missing silent playback marker")
            }
            func open(_ tab: String, _ label: String, _ id: String) {
                let section = primaryTab(app, tab)
                XCTAssertTrue(section.waitForExistence(timeout: 5))
                section.tap()
                let button = app.buttons[id]
                for _ in 0..<10 where !button.isHittable { app.swipeUp(velocity: .slow) }
                XCTAssertTrue(button.isHittable)
                button.tap()
            }
            let note = app.staticTexts["selected-note"]
            open("training", language == "en" ? "Training" : "训练", "explorer")
            XCTAssertTrue(note.wait(for: \.label, toEqual: "C4", timeout: 5))
            XCTAssertEqual(app.staticTexts["selected-solfege"].label, "Do")
            XCTAssertEqual(app.staticTexts["frequency"].label.replacingOccurrences(of: ",", with: "."), "261.63 Hz")
            XCTAssertTrue(app.buttons["play"].exists)
            XCTAssertFalse(app.buttons["stop"].waitForExistence(timeout: 1))
            capture("FreeExplorer-" + language)
            open("home", language == "en" ? "Home" : "首页", "daily")
            XCTAssertTrue(note.wait(for: \.label, toEqual: "A4", timeout: 5))
            XCTAssertEqual(app.staticTexts["selected-solfege"].label, "La")
            XCTAssertEqual(app.staticTexts["frequency"].label.replacingOccurrences(of: ",", with: "."), "440.00 Hz")
            XCTAssertTrue(app.buttons["play"].exists)
            XCTAssertFalse(app.buttons["stop"].waitForExistence(timeout: 1))
        }
    }

    // Use default text size and at least 343 pt of available width after horizontal padding.
    func testSilentExplorerPianoKeys() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", "en", "-solfege", "YES", "--pitchlab-silent-direction=" + session]
        app.launch()
        defer { app.terminate() }
        guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
            return XCTFail("Missing silent playback marker")
        }
        let open = app.buttons["daily"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        if !open.isHittable { app.swipeUp() }
        open.tap()
        let note = app.staticTexts["selected-note"]
        XCTAssertTrue(note.wait(for: \.label, toEqual: "A4", timeout: 5))
        let keys = (60...71).map { app.buttons["note-\($0)"] }
        for _ in 0..<3 where !keys[0].isHittable || !keys[1].isHittable { app.swipeUp(velocity: .slow) }
        for key in keys {
            XCTAssertTrue(key.isHittable)
            XCTAssertGreaterThanOrEqual(key.frame.width, 44)
            XCTAssertGreaterThanOrEqual(key.frame.height, 44)
        }
        let whites = [0, 2, 4, 5, 7, 9, 11].map { keys[$0].frame }
        for (left, right) in zip(whites, whites.dropFirst()) {
            XCTAssertEqual(left.maxX, right.minX, accuracy: 1)
            XCTAssertEqual(left.maxY, right.maxY, accuracy: 1)
        }
        capture("Piano")
        for (pitch, name) in [(1, "C♯4"), (3, "D♯4"), (6, "F♯4"), (8, "G♯4"), (10, "A♯4")] {
            let sharp = keys[pitch]
            XCTAssertEqual(sharp.frame.midX, keys[pitch - 1].frame.maxX, accuracy: 1)
            XCTAssertEqual(sharp.frame.minY, whites[0].minY, accuracy: 1)
            XCTAssertGreaterThanOrEqual(whites[0].maxY - sharp.frame.maxY, 44)
            sharp.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.6)).tap()
            XCTAssertTrue(note.wait(for: \.label, toEqual: name, timeout: 4))
            XCTAssertTrue(sharp.isSelected)
        }
        // Hit the opposite half of C♯, then the exposed portions of C and D.
        keys[1].coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.6)).tap()
        XCTAssertTrue(note.wait(for: \.label, toEqual: "C♯4", timeout: 4))
        capture("PianoSharp")
        for (pitch, x, name) in [(0, 0.8, "C4"), (2, 0.2, "D4")] {
            keys[pitch].coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.82)).tap()
            XCTAssertTrue(note.wait(for: \.label, toEqual: name, timeout: 4))
        }
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["playback-error"].exists)
    }

    func testSilentExplorerOctaveSteps() {
        continueAfterFailure = false
        let app = XCUIApplication()
        for language in ["en", "zh-Hans"] {
            let session = UUID().uuidString
            app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
            app.launchArguments = ["-language", language, "--pitchlab-silent-direction=" + session,
                                   "--pitchlab-wait-for-stop=" + session]
            app.launch()
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                app.terminate()
                return XCTFail("Missing silent playback marker")
            }
            let open = app.buttons["daily"]
            for _ in 0..<3 where !open.isHittable { app.swipeUp() }
            XCTAssertTrue(open.isHittable)
            open.tap()
            let note = app.staticTexts["selected-note"]
            XCTAssertTrue(note.wait(for: \.label, toEqual: "A4", timeout: 5))
            let lower = app.buttons["octave-down"]
            let raise = app.buttons["octave-up"]
            for _ in 0..<3 where !lower.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(lower.isHittable && raise.isHittable)
            XCTAssertEqual(lower.label, language == "en" ? "Lower one octave" : "降低一个八度")
            XCTAssertEqual(raise.label, language == "en" ? "Raise one octave" : "升高一个八度")
            for (step, octave) in [(lower, 3), (lower, 2), (raise, 3), (raise, 4), (raise, 5), (raise, 6)] {
                step.tap()
                XCTAssertTrue(note.wait(for: \.label, toEqual: "A\(octave)", timeout: 4))
                XCTAssertEqual(step.value as? String, "C\(octave) – B\(octave)")
                XCTAssertEqual(lower.isEnabled, octave > 2)
                XCTAssertEqual(raise.isEnabled, octave < 6)
                XCTAssertFalse(app.buttons["stop"].exists)
            }
            capture("OctaveSteps-" + language)
            let menu = app.buttons["octave"]
            for _ in 0..<2 where !menu.isHittable { app.swipeDown() }
            XCTAssertTrue(menu.isHittable)
            menu.tap()
            let fourth = app.buttons["C4 – B4"]
            XCTAssertTrue(fourth.waitForExistence(timeout: 4))
            fourth.tap()
            XCTAssertTrue(note.wait(for: \.label, toEqual: "A4", timeout: 4))
            XCTAssertTrue(app.staticTexts["frequency"].label.contains("440"))

            // Outlast normal silent completion, then require a stop before the fixture deadline.
            let play = app.buttons["play"]
            let stop = app.buttons["stop"]
            XCTAssertTrue(play.isHittable && raise.isHittable)
            let started = ContinuousClock.now
            play.tap()
            XCTAssertTrue(stop.waitForExistence(timeout: 3))
            XCTAssertFalse(play.waitForExistence(timeout: 1.3))
            XCTAssertTrue(stop.exists)
            raise.tap()
            XCTAssertTrue(play.waitForExistence(timeout: 4))
            XCTAssertFalse(stop.exists)
            XCTAssertFalse(app.descendants(matching: .any)["playback-error"].exists)
            XCTAssertLessThan(started.duration(to: .now), .seconds(20))
            XCTAssertEqual(note.label, "A5")
            XCTAssertTrue(app.staticTexts["frequency"].label.contains("880"))
            app.terminate()
        }
    }

    func testSilentExplorerShortcutLabels() {
        continueAfterFailure = false
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let app = XCUIApplication()
        for language in ["en", "zh-Hans"] {
            let session = UUID().uuidString
            app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
            app.launchArguments = ["-language", language, "-appearance", language == "zh-Hans" ? "dark" : "light", "-solfege", "YES", "--pitchlab-silent-direction=" + session]
            app.launch()
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                app.terminate()
                return XCTFail("Missing silent playback marker")
            }
            let open = app.buttons["daily"]
            XCTAssertTrue(open.waitForExistence(timeout: 5))
            if !open.isHittable { app.swipeUp() }
            open.tap()
            XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
            let heading = app.staticTexts["explorer-heading"]
            let title = language == "en" ? "Tone Explorer" : "音符探索"
            let inline = app.navigationBars[title]
            // Compact iPad windows retain keyboard support but show the system tab bar.
            if pad && !app.tabBars.firstMatch.exists {
                let home = primaryTab(app, "home")
                XCTAssertTrue(home.waitForExistence(timeout: 5))
                XCTAssertTrue(heading.waitForExistence(timeout: 5))
                XCTAssertEqual(heading.label, title)
                XCTAssertFalse(inline.exists)
                XCTAssertGreaterThanOrEqual(heading.frame.minY, home.frame.maxY)
                capture("ExplorerHeading-" + language)
            } else {
                XCTAssertTrue(inline.waitForExistence(timeout: 5))
                XCTAssertFalse(heading.exists)
            }
            let control = app.descendants(matching: .any)["explorer-note-shortcuts"].firstMatch
            let natural = app.buttons["note-60"]
            let sharp = app.buttons["note-61"]
            for _ in 0..<3 where !natural.isHittable { app.swipeUp() }
            XCTAssertTrue(natural.isHittable)
            for key in [natural, sharp] {
                XCTAssertGreaterThanOrEqual(key.frame.width, 44)
                XCTAssertGreaterThanOrEqual(key.frame.height, 44)
            }
            XCTAssertEqual(natural.label, "C4, Do")
            XCTAssertEqual(sharp.label, "C♯4, Do♯")
            capture("ExplorerKeys-" + language)
            if pad {
                let prefix = language == "en" ? "Keyboard shortcut " : "键盘快捷键 "
                XCTAssertEqual(natural.value as? String, prefix + "A")
                XCTAssertEqual(sharp.value as? String, prefix + "W")
                if !control.isHittable { app.swipeDown() }
                XCTAssertTrue(control.isHittable)
                XCTAssertEqual(control.label, language == "en" ? "Focus note shortcuts" : "聚焦音符快捷键")
                XCTAssertEqual(control.value as? String, language == "en"
                    ? "Select this control to play notes with the keyboard." : "选中此控件后可用键盘播放音符。")
                control.tap()
                XCTAssertEqual(control.value as? String, language == "en" ? "Note shortcuts focused" : "音符快捷键已聚焦")
                app.typeKey("w", modifierFlags: [])
                XCTAssertEqual(app.staticTexts["selected-note"].label, "C♯4")
                XCTAssertTrue(sharp.isSelected)
            } else {
                XCTAssertFalse(control.exists)
                XCTAssertTrue((natural.value as? String ?? "").isEmpty)
                XCTAssertTrue((sharp.value as? String ?? "").isEmpty)
            }
            app.terminate()
        }
    }
    #endif

    // These two legacy flows exercise real note controls. Require the existing
    // silent guard in the simulator before sending any key or playback action.
    private func launchExplorer(_ app: XCUIApplication) {
        let id = UUID().uuidString
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = id
        #if DEBUG && targetEnvironment(simulator)
        app.launchArguments.append("--pitchlab-silent-direction=" + id)
        #endif
        app.launch()
        #if DEBUG && targetEnvironment(simulator)
        XCTAssertTrue(app.staticTexts["silent-direction-" + id].waitForExistence(timeout: 12))
        #endif
    }

    func testExplorerNoteKeysRequireScopedFocusOnIPad() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-language", "en"]
        launchExplorer(app)
        let open = app.buttons["daily"]
        XCTAssertTrue(open.waitForExistence(timeout: 8))
        open.tap()
        let note = app.staticTexts["selected-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        XCTAssertEqual(note.label, "A4")
        let control = app.descendants(matching: .any)["explorer-note-shortcuts"].firstMatch
        app.typeKey("a", modifierFlags: [])
        XCTAssertEqual(note.label, "A4")
        XCTAssertTrue(control.isHittable)
        control.tap()
        XCTAssertEqual(control.value as? String, "Note shortcuts focused")
        app.typeKey("a", modifierFlags: [])
        XCTAssertEqual(note.label, "C4")
        app.typeKey("u", modifierFlags: .alternate)
        XCTAssertEqual(note.label, "C4")
        app.typeKey("k", modifierFlags: [])
        XCTAssertEqual(note.label, "C4")
        app.typeKey("j", modifierFlags: .shift)
        XCTAssertEqual(note.label, "B4")

        let settings = primaryTab(app, "settings")
        XCTAssertTrue(settings.isHittable)
        settings.tap()
        XCTAssertFalse(control.isHittable)
        app.typeKey("a", modifierFlags: [])
        XCTAssertFalse(note.isHittable)

        primaryTab(app, "home").tap()
        if open.isHittable { open.tap() }
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let preservedNote = note.label
        app.typeKey(preservedNote == "C4" ? "j" : "a", modifierFlags: [])
        XCTAssertEqual(note.label, preservedNote)
    }

    func testA3LanguageRoundTripPreservesNavigation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        launchExplorer(app)
        defer { app.terminate() }
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        func tab(_ id: String) {
            let item = primaryTab(app, id)
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 5), id)
            item.tap()
        }
        func language(_ chinese: Bool) {
            let label = chinese ? "简体中文" : "English"
            let choice = app.segmentedControls["language"].buttons[label]
            XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 5))
            if !choice.isSelected { choice.tap() }
            XCTAssertTrue(choice.wait(for: \.isSelected, toEqual: true, timeout: 5))
            XCTAssertTrue(app.navigationBars[chinese ? "设置" : "Settings"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts[chinese ? "语言" : "Language"].waitForExistence(timeout: 5))
            for (id, title) in [("home", chinese ? "首页" : "Home"),
                                ("training", chinese ? "训练" : "Training"),
                                ("history", chinese ? "记录" : "History"),
                                ("settings", chinese ? "设置" : "Settings")] {
                XCTAssertTrue(primaryTab(app, id).wait(for: \.label, toEqual: title, timeout: 5), id)
            }
            capture(chinese ? "A3-Language-Chinese" : "A3-Language-English")
        }
        tab("settings")
        language(true)
        tab("home")
        let today = pad ? app.staticTexts["今天"].firstMatch : app.navigationBars["今天"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        tab("training")
        let trainingTitle = pad ? app.staticTexts["训练"].firstMatch : app.navigationBars["训练"]
        XCTAssertTrue(trainingTitle.waitForExistence(timeout: 5))
        let explorer = app.buttons["explorer"]
        for _ in 0..<10 where !explorer.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(explorer.isHittable)
        explorer.tap()
        let note = app.staticTexts["selected-note"]
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        app.buttons["note-62"].tap()
        XCTAssertEqual(note.label, "D4")
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["stop"].exists)
        tab("settings")
        language(false)
        tab("home")
        let englishToday = pad ? app.staticTexts["Today"].firstMatch : app.navigationBars["Today"]
        XCTAssertTrue(englishToday.waitForExistence(timeout: 5))
        tab("history")
        XCTAssertTrue(app.navigationBars["History"].waitForExistence(timeout: 5))
        tab("training")
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let englishExplorer = pad ? app.staticTexts["explorer-heading"] : app.navigationBars["Tone Explorer"]
        XCTAssertTrue(englishExplorer.waitForExistence(timeout: 5))
        if pad { XCTAssertEqual(englishExplorer.label, "Tone Explorer") }
        XCTAssertEqual(note.label, "D4")
        XCTAssertFalse(app.buttons["stop"].exists)
        tab("settings")
        language(true)
        tab("history")
        XCTAssertTrue(app.navigationBars["记录"].waitForExistence(timeout: 5))
        tab("training")
        XCTAssertTrue(note.waitForExistence(timeout: 5))
        let chineseExplorer = pad ? app.staticTexts["explorer-heading"] : app.navigationBars["音符探索"]
        XCTAssertTrue(chineseExplorer.waitForExistence(timeout: 5))
        if pad { XCTAssertEqual(chineseExplorer.label, "音符探索") }
        XCTAssertEqual(note.label, "D4")
        XCTAssertFalse(app.buttons["stop"].exists)
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(trainingTitle.waitForExistence(timeout: 5))
    }

    func testPractice() {
        continueAfterFailure = false
        let app = XCUIApplication()
        launchExplorer(app)
        func section(_ id: String, _ label: String) {
            let item = primaryTab(app, id)
            XCTAssertTrue(item.waitForExistence(timeout: 5))
            item.tap()
        }

        XCTAssertTrue(app.buttons["daily"].waitForExistence(timeout: 10))
        let startedInEnglish = app.buttons["daily"].label.contains("Tone Explorer")
        if startedInEnglish {
            section("settings", "Settings")
            app.buttons["简体中文"].tap()
            XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
            section("home", "首页")
        }
        capture("Home")
        section("training", "训练")
        XCTAssertTrue(app.buttons["explorer"].waitForExistence(timeout: 5))
        capture("Training")
        for _ in 0..<10 where !app.buttons["explorer"].isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(app.buttons["explorer"].isHittable)
        app.buttons["explorer"].tap()
        XCTAssertTrue(app.staticTexts["selected-note"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C4")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("261"))
        capture("Explorer")
        app.buttons["play"].tap()
        XCTAssertTrue(app.buttons["stop"].exists)
        app.buttons["stop"].tap()
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 2))
        app.buttons["note-62"].tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "D4")
        app.buttons["note-60"].tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C4")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("261"))
        func chooseOctave(_ octave: Int) {
            let picker = app.buttons["octave"]
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            let option = app.buttons["C\(octave) – B\(octave)"]
            XCTAssertTrue(option.waitForExistence(timeout: 5))
            option.tap()
        }
        chooseOctave(2)
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C2")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("65"))
        XCTAssertTrue(app.buttons["play"].exists)
        chooseOctave(6)
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C6")
        let upper = app.buttons["note-95"]
        if !upper.isHittable { app.swipeUp() }
        XCTAssertTrue(upper.waitForExistence(timeout: 5))
        upper.tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "B6")
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("1975") ||
                      app.staticTexts["frequency"].label.contains("1,975"))
        if !app.buttons["octave"].isHittable { app.swipeDown() }
        chooseOctave(5)
        XCTAssertEqual(app.staticTexts["selected-note"].label, "B5")
        XCTAssertTrue(app.buttons["play"].exists)
        app.buttons["note-72"].tap()
        XCTAssertEqual(app.staticTexts["selected-note"].label, "C5")
        app.buttons["note-81"].tap()
        XCTAssertTrue(app.staticTexts["frequency"].label.contains("880"))
        XCTAssertTrue(app.buttons["play"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["playback-error"].exists)
        app.buttons["play"].tap()
        section("history", "记录")
        XCTAssertTrue(app.staticTexts["还没有训练记录"].waitForExistence(timeout: 5))
        capture("HistoryEmpty")
        section("settings", "设置")
        XCTAssertTrue(app.buttons["English"].waitForExistence(timeout: 5))
        // Data/privacy is a secondary form. Verify the build status there,
        // then navigate back to the original language controls.
        openDataPrivacy(app)
        let offline = app.descendants(matching: .any)["offline-history"].firstMatch
        let english = app.buttons["English"]
        for _ in 0..<6 where !offline.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(offline.exists)
        XCTAssertTrue(offline.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["local-history"].firstMatch.exists)
        capture("OfflineHistory")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
        for _ in 0..<6 where !english.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(english.isHittable)
        capture("Settings")
        english.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        capture("English")
        if startedInEnglish { return }
        app.buttons["简体中文"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))
    }
}
