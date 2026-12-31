import SwiftUI

extension Color {
    // Semantic sRGB values from the root Design.md and src/styles/app.css.
    static let pitchPage = themed(light: 0xF8F9FC, dark: 0x13131C)
    static let pitchSurface = themed(light: 0xFFFFFF, dark: 0x1F202D)
    static let pitchInk = themed(light: 0x171822, dark: 0xF6F5FC)
    static let pitchMuted = themed(light: 0x5F6474, dark: 0xBDC0D3)
    static let pitchRule = themed(light: 0xDFE1E9, dark: 0x3A3D4C)
    static let pitch = themed(light: 0x7234DF, dark: 0xC39BFF)
    static let pitchOnPrimary = themed(light: 0xFFFFFF, dark: 0x201333)
    static let pitchSelection = themed(light: 0xF3EDFF, dark: 0x35294A)
    static let pitchPositive = themed(light: 0x04795B, dark: 0x56E3BD)
    static let pitchNegative = themed(light: 0xB42939, dark: 0xFF959E)
    static let pitchHeroStart = themed(light: 0xEEE8FF, dark: 0x352651)
    static let pitchHeroMiddle = themed(light: 0xF2EAFF, dark: 0x352651)
    static let pitchHeroEnd = themed(light: 0xEBDDFF, dark: 0x352651)
    static let pitchHeroInk = themed(light: 0x171422, dark: 0xF6F5FC)
    static let pitchHeroMuted = themed(light: 0x454356, dark: 0xE5E4F5)
    static let pitchActionStart = themed(light: 0x7132E4, dark: 0x7132E4)
    static let pitchActionEnd = themed(light: 0x8035DC, dark: 0x8035DC)
    static let pitchActionInk = themed(light: 0xFFFFFF, dark: 0xFFFFFF)

    private static func themed(light: UInt32, dark: UInt32) -> Color {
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
