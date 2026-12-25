import SwiftUI
import Testing
@testable import PitchLab

@MainActor
struct PitchPaletteTests {
    @Test func resolvesDesignRolesInEachAppearance() {
        let light = UITraitCollection(userInterfaceStyle: .light)
        let dark = UITraitCollection(userInterfaceStyle: .dark)
        let roles: [(Color, UInt32, UInt32)] = [
            (.pitchPage, 0xF8F9FC, 0x13131C), (.pitchSurface, 0xFFFFFF, 0x1F202D),
            (.pitchInk, 0x171822, 0xF6F5FC), (.pitchMuted, 0x5F6474, 0xBDC0D3),
            (.pitchRule, 0xDFE1E9, 0x3A3D4C), (.pitch, 0x7234DF, 0xC39BFF),
            (.pitchSelection, 0xF3EDFF, 0x35294A),
            (.pitchPositive, 0x04795B, 0x56E3BD), (.pitchNegative, 0xB42939, 0xFF959E),
            (.pitchHeroStart, 0xEEE8FF, 0x352651), (.pitchHeroMiddle, 0xF2EAFF, 0x352651),
            (.pitchHeroEnd, 0xEBDDFF, 0x352651),
            (.pitchHeroInk, 0x171422, 0xF6F5FC), (.pitchHeroMuted, 0x454356, 0xE5E4F5),
            (.pitchActionStart, 0x7132E4, 0x7132E4), (.pitchActionEnd, 0x8035DC, 0x8035DC),
            (.pitchActionInk, 0xFFFFFF, 0xFFFFFF),
        ]
        for (color, expectedLight, expectedDark) in roles {
            #expect(hex(color, light) == expectedLight)
            #expect(hex(color, dark) == expectedDark)
        }
    }

    private func hex(_ color: Color, _ traits: UITraitCollection) -> UInt32? {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        var resolved = false
        traits.performAsCurrent {
            resolved = UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        }
        guard resolved, alpha == 1 else { return nil }
        return UInt32((red * 255).rounded()) << 16 |
            UInt32((green * 255).rounded()) << 8 |
            UInt32((blue * 255).rounded())
    }
}
