import XCTest

/// The same four destinations can be rendered by the system bottom tab bar
/// or by the regular-width iPad capsule. Exact names are stable in both
/// supported app locales; this query also keeps working as a locale switches.
@MainActor
func primaryTab(_ app: XCUIApplication, _ id: String) -> XCUIElement {
    let names: [String] = switch id {
    case "home": ["Home", "首页"]
    case "training": ["Training", "训练"]
    case "history": ["History", "记录"]
    case "settings": ["Settings", "设置"]
    default: [id]
    }
    return app.buttons.matching(NSPredicate(format: "identifier == %@ OR label IN %@", id, names)).firstMatch
}

/// Data operations now live one level below the everyday Settings form.
/// Use the actual visible navigation link; preserve every downstream test.
@MainActor
func openDataPrivacy(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let page = app.navigationBars.matching(NSPredicate(format: "identifier IN %@ OR label IN %@",
        ["Data and privacy", "数据与隐私"], ["Data and privacy", "数据与隐私"])).firstMatch
    if page.exists { return }
    let row = app.buttons["data-privacy"].firstMatch
    func visible() -> Bool {
        guard row.isHittable else { return false }
        let home = primaryTab(app, "home")
        let lower = home.exists && home.frame.midY > app.frame.midY ? home.frame.minY : app.frame.maxY
        let upper = app.navigationBars.firstMatch.frame.maxY
        return row.frame.midY >= upper + 4 && row.frame.midY <= lower - 4
    }
    for _ in 0..<16 where !visible() {
        if row.exists && row.frame.midY < app.frame.midY { app.swipeDown(velocity: .slow) }
        else { app.swipeUp(velocity: .slow) }
    }
    XCTAssertTrue(visible(), "Data and privacy entry", file: file, line: line)
    XCTAssertGreaterThanOrEqual(row.frame.height, 44, file: file, line: line)
    row.tap()
    XCTAssertTrue(page.waitForExistence(timeout: 6), "Data and privacy page", file: file, line: line)
}
