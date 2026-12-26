import XCTest

@MainActor
final class ManualSyncTests: XCTestCase {
    private func capture(_ name: String) {
        let image = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        image.name = "Manual\(name)"
        image.lifetime = .keepAlways
        add(image)
    }

    func testExchangeShowsDistinctSourcesInHistory() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let sample = folder.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        app.launchEnvironment["PITCHLAB_EXCHANGE_SAMPLE"] = try String(contentsOf: sample, encoding: .utf8)
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans"]
        app.launch()
        func section(_ name: String, _ chinese: String) {
            let button = pad ? app.descendants(matching: .any)[name].firstMatch : app.tabBars.buttons[chinese]
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
        }
        section("settings", "设置")
        let exchange = app.buttons["direction-exchange"]
        for _ in 0..<3 where !exchange.isHittable { app.swipeUp() }
        XCTAssertTrue(exchange.isHittable)
        exchange.tap()
        XCTAssertTrue(app.descendants(matching: .any)["simulated-provider"].firstMatch.waitForExistence(timeout: 8))
        capture("Exchange")
        app.buttons["manual-download"].tap()
        XCTAssertTrue(app.buttons["manual-confirm"].waitForExistence(timeout: 8))
        capture("Preview")
        app.buttons["manual-confirm"].tap()
        XCTAssertTrue(app.staticTexts["manual-notice"].waitForExistence(timeout: 8))
        section("history", "记录")
        for (id, score) in [("exchange-web", "6 / 10"), ("exchange-apple", "8 / 10")] {
            let item = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(item.waitForExistence(timeout: 8))
            XCTAssertTrue(item.label.contains(score))
        }
        capture("History")
        for (id, showsTrials) in [("exchange-web", true), ("exchange-apple", false)] {
            app.descendants(matching: .any)[id].firstMatch.tap()
            XCTAssertTrue(app.descendants(matching: .any)["history-detail-score"].firstMatch.waitForExistence(timeout: 5))
            assertRoundTitle(app, expected: pad ? "Round details" : "训练详情")
            capture(showsTrials ? "WebTitle" : "AppleTitle")
            let conditions = app.buttons["history-detail-conditions"].firstMatch
            for metric in ["practice-mean-time", "practice-median-time"] {
                let timing = app.descendants(matching: .any)[metric].firstMatch
                if showsTrials {
                    XCTAssertTrue(timing.waitForExistence(timeout: 5))
                    XCTAssertEqual(timing.value as? String, "130 ms")
                } else {
                    XCTAssertFalse(timing.exists)
                }
            }
            if showsTrials {
                XCTAssertTrue(conditions.waitForExistence(timeout: 5))
                conditions.tap()
                let protocolLabel = app.descendants(matching: .any)["history-detail-web-protocol"].firstMatch
                for _ in 0..<2 where !protocolLabel.exists { app.swipeUp() }
                XCTAssertTrue(protocolLabel.waitForExistence(timeout: 5))
                if !conditions.isHittable { app.swipeDown() }
                conditions.tap()
                let trial = app.descendants(matching: .any)["history-detail-trial-1"].firstMatch
                if !trial.isHittable { app.swipeUp() }
                XCTAssertTrue(trial.waitForExistence(timeout: 5))
                XCTAssertTrue(trial.label.contains(pad ? "Expected answer" : "正确答案"))
                XCTAssertTrue(trial.label.contains(pad ? "Frequency pair" : "音对频率"))
                XCTAssertTrue(trial.label.contains(pad ? "Replays" : "重播次数"))
                XCTAssertFalse(app.staticTexts["history-detail-summary-only"].exists)
            } else {
                XCTAssertFalse(conditions.exists)
                XCTAssertTrue(app.staticTexts["history-detail-summary-only"].exists)
                XCTAssertFalse(app.descendants(matching: .any)["history-detail-trial-1"].firstMatch.exists)
            }
            app.navigationBars.firstMatch.buttons.firstMatch.tap()
        }

        app.buttons["history-filters"].tap()
        let source = app.descendants(matching: .any)["history-source-filter"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        let webFilter = app.buttons[pad ? "Imported Web trials" : "导入的 Web 逐题记录"].firstMatch
        XCTAssertTrue(webFilter.waitForExistence(timeout: 5))
        webFilter.tap()
        // Collapse the controls so a lazy List cannot hide the second source offscreen.
        app.buttons["history-filters"].tap()
        let web = app.descendants(matching: .any)["exchange-web"].firstMatch
        let apple = app.descendants(matching: .any)["exchange-apple"].firstMatch
        XCTAssertTrue(web.waitForExistence(timeout: 5))
        XCTAssertTrue(web.isHittable && web.label.contains("6 / 10"))
        XCTAssertFalse(apple.exists)
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        capture("FilterWeb")
        app.buttons["history-filter-reset"].tap()
        XCTAssertTrue(apple.waitForExistence(timeout: 5))
        XCTAssertTrue(apple.isHittable && apple.label.contains("8 / 10"))
        XCTAssertTrue(web.isHittable && web.label.contains("6 / 10"))
        XCTAssertFalse(app.buttons["history-export-csv"].exists)
        capture("FilterReset")

        func protocolFilter(_ option: String) {
            app.buttons["history-filters"].tap()
            let picker = app.buttons["history-protocol-filter"].firstMatch
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            picker.tap()
            let choice = app.buttons[option].firstMatch
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            app.buttons["history-filters"].tap()
        }
        protocolFilter("pitch-direction v1")
        XCTAssertTrue(web.isHittable && web.label.contains("6 / 10"))
        XCTAssertFalse(apple.exists)
        XCTAssertFalse(app.buttons["history-export-json"].exists)
        capture("ProtocolWeb")
        protocolFilter(pad ? "No Web protocol ID" : "无 Web 协议 ID")
        XCTAssertTrue(apple.isHittable && apple.label.contains("8 / 10"))
        XCTAssertFalse(web.exists)
        XCTAssertFalse(app.buttons["history-export-json"].exists)
        capture("ProtocolApple")
        app.buttons["history-filter-reset"].tap()
        XCTAssertTrue(web.isHittable && apple.isHittable)
    }

    func testPreviewCancelDownloadAndUploadWithSimulatedProviders() {
        continueAfterFailure = false
        let app = XCUIApplication()
        let pad = UIDevice.current.userInterfaceIdiom == .pad
        app.launchArguments = ["-language", pad ? "en" : "zh-Hans"]
        app.launchEnvironment["PITCHLAB_TEST_HISTORY"] = UUID().uuidString
        app.launchEnvironment["PITCHLAB_MANUAL_FIXTURE"] = "1"
        app.launch()
        func section(_ name: String, _ chinese: String) {
            let button = pad ? app.descendants(matching: .any)[name].firstMatch : app.tabBars.buttons[chinese]
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            button.tap()
        }
        func tap(_ id: String) {
            let button = app.buttons[id].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: 8))
            button.tap()
        }
        section("settings", "设置")
        // History and appearance settings can push this lazy Form row offscreen.
        let manual = app.buttons["manual-sync"].firstMatch
        for _ in 0..<3 where !manual.isHittable { app.swipeUp() }
        XCTAssertTrue(manual.isHittable)
        tap("manual-sync")
        XCTAssertTrue(app.descendants(matching: .any)["simulated-provider"].firstMatch.waitForExistence(timeout: 8))
        capture("Gist")
        tap("manual-download")
        XCTAssertTrue(app.buttons["manual-confirm"].waitForExistence(timeout: 8))
        capture("Download")
        tap("manual-cancel")
        // A cancelled download must not have added the row.
        tap("manual-download")
        tap("manual-confirm")
        let status = app.staticTexts["manual-notice"]
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(status.label, pad ? "Download saved on this device." : "下载完成，已保存到本机。")
        app.segmentedControls.buttons["WebDAV"].tap()
        tap("manual-upload")
        XCTAssertTrue(app.buttons["manual-confirm"].waitForExistence(timeout: 8))
        capture("Upload")
        tap("manual-confirm")
        XCTAssertTrue(status.waitForExistence(timeout: 8))
        XCTAssertEqual(status.label, pad ? "Upload verified." : "上传完成，已回读核对。")
        section("history", "记录")
        let rows = app.descendants(matching: .any).matching(identifier: "history-practice")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(rows.firstMatch.label.contains("8 / 10"))
    }
}
