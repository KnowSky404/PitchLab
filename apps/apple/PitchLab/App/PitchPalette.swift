import SwiftUI

extension Color {
    // Paired with the Light and Dark properties in src/styles/app.css.
    static let pitch = webColor(light: 0x7234DF, dark: 0xC39BFF)
    static let pitchTabSurface = webColor(light: 0xFFFFFF, dark: 0x1F202D)
    static let pitchTabSelection = webColor(light: 0xF3EDFF, dark: 0x35294A)
    static let pitchTabInk = webColor(light: 0x171822, dark: 0xF6F5FC)
    static let pitchTabRule = webColor(light: 0xDFE1E9, dark: 0x3A3D4C)

    private static func webColor(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}
