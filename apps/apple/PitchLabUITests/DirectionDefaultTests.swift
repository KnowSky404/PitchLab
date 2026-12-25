#if DEBUG && targetEnvironment(simulator)
import XCTest

@MainActor
final class DirectionDefaultTests: XCTestCase {
    func testSilentDefaultEnglish() { checkDefault(english: true) }
    func testSilentDefaultChinese() { checkDefault(english: false) }

    private func checkDefault(english: Bool) {
        continueAfterFailure = false
        let app = XCUIApplication()
        let session = UUID().uuidString
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = session
        app.launchArguments = ["-language", english ? "en" : "zh-Hans", "--pitchlab-silent-direction=" + session]
        defer { app.terminate() }

        func launchIsolated() -> Bool {
            app.launch()
            guard app.staticTexts["silent-direction-" + session].waitForExistence(timeout: 10) else {
                XCTFail("Missing isolated silent session. No settings changed on this launch.")
                return false
            }
            return true
        }

        func tab(_ id: String, _ label: String) {
            let button = pad ? app.buttons[id] : app.tabBars.buttons[label]
            XCTAssertTrue(button.waitForExistence(timeout: 5))
            button.tap()
        }

        func reveal(_ item: XCUIElement, towardTop: Bool = false) {
            for _ in 0..<5 where !item.isHittable {
                if towardTop { app.swipeDown(velocity: .slow) }
                else { app.swipeUp(velocity: .slow) }
            }
            XCTAssertTrue(item.isHittable)
        }

        func capture(_ name: String) {
            let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            image.name = name + (english ? "-en" : "-zh-Hans")
            image.lifetime = .keepAlways
            add(image)
        }

        func selected(_ level: Int) {
            let button = app.buttons["interval-\(level)"]
            for _ in 0..<5 where !button.exists { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(button.exists)
            XCTAssertTrue(button.isSelected, "Expected \(level) cents")
        }

        guard launchIsolated() else { return }
        tab("training", english ? "Training" : "训练")
        XCTAssertTrue(app.buttons["direction"].waitForExistence(timeout: 5))
        app.buttons["direction"].tap()
        selected(1200)

        tab("settings", english ? "Settings" : "设置")
        let picker = app.buttons["default-practice-difficulty"]
        reveal(picker)
        // The native menu exposes its title and selected option in a single label.
        let title = english ? "Default practice difficulty, " : "默认练习难度、"
        let unit = english ? " cents" : " 音分"
        XCTAssertTrue([title + "1,200" + unit, title + "1200" + unit].contains(picker.label),
                      "Unexpected initial interval: \(picker.label)")
        picker.tap()
        let choice = app.buttons[english ? "700 cents" : "700 音分"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5))
        choice.tap()
        XCTAssertTrue(choice.waitForNonExistence(timeout: 5))
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        XCTAssertEqual(picker.label, title + "700" + unit)
        capture("DefaultSetting")

        tab("training", english ? "Training" : "训练")
        selected(700)
        let practiceOverride = app.buttons["interval-25"]
        reveal(practiceOverride)
        practiceOverride.tap()
        selected(25)
        let assessment = app.segmentedControls.buttons[english ? "Assessment" : "测评"]
        reveal(assessment, towardTop: true)
        assessment.tap()
        selected(1200)
        let assessmentOverride = app.buttons["interval-400"]
        reveal(assessmentOverride)
        assessmentOverride.tap()
        selected(400)
        let practice = app.segmentedControls.buttons[english ? "Practice" : "练习"]
        reveal(practice, towardTop: true)
        practice.tap()
        selected(700)

        app.terminate()
        guard launchIsolated() else { return }
        let home = app.buttons["home-direction"]
        reveal(home)
        home.tap()
        selected(700)
        reveal(app.buttons["interval-700"])
        capture("DefaultPractice")
    }
}
#endif
