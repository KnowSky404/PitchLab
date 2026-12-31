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
