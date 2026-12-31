import SwiftUI

/// The navigation bar bridges to UIKit and can hold a previously resolved
/// SwiftUI localized title across app-language changes. Resolve the title
/// from the same language resource as the current locale without replacing
/// the NavigationStack or the state of its retained screens.
private struct PitchNavigationTitle: ViewModifier {
    @Environment(\.locale) private var locale
    let title: String.LocalizationValue
    let visible: Bool

    func body(content: Content) -> some View {
        let strings = Bundle.main.url(forResource: locale.identifier, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? .main
        content.navigationTitle(Text(verbatim: visible ? String(localized: title, bundle: strings) : ""))
    }
}

extension View {
    func pitchNavigationTitle(_ title: String.LocalizationValue, visible: Bool = true) -> some View {
        modifier(PitchNavigationTitle(title: title, visible: visible))
    }

    func pitchPage() -> some View {
        self
            .foregroundStyle(Color.pitchInk)
            .background(Color.pitchPage.ignoresSafeArea())
    }

    func pitchListPage() -> some View {
        self
            .scrollContentBackground(.hidden)
            .pitchPage()
    }

    func pitchPanel(corner: CGFloat = 18, selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner)
        return self
            .background(selected ? Color.pitchSelection : Color.pitchSurface, in: shape)
            .overlay {
                shape.strokeBorder(selected ? Color.pitch : Color.pitchRule, lineWidth: selected ? 2 : 1)
                    .allowsHitTesting(false)
            }
    }

    func pitchRow() -> some View {
        self
            .listRowBackground(Color.pitchSurface)
            .listRowSeparatorTint(.pitchRule)
    }

    func pitchHero() -> some View {
        self
            .foregroundStyle(Color.pitchHeroInk)
            .background {
                RoundedRectangle(cornerRadius: 22)
                    .fill(.linearGradient(
                        stops: [.init(color: .pitchHeroStart, location: 0),
                                .init(color: .pitchHeroMiddle, location: 0.4),
                                .init(color: .pitchHeroEnd, location: 1)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
            }
    }
}

struct PitchActionStyle: ButtonStyle {
    enum Role { case primary, secondary }

    var role: Role = .primary
    var solid = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(minHeight: 44)
            .foregroundStyle(role == .primary ? (solid ? Color.pitchOnPrimary : Color.pitchActionInk) : Color.pitch)
            .background {
                if role == .primary && solid {
                    shape.fill(Color.pitch)
                } else if role == .primary {
                    shape.fill(.linearGradient(
                        colors: [.pitchActionStart, .pitchActionEnd],
                        startPoint: UnitPoint(x: 0, y: 0.37), endPoint: UnitPoint(x: 1, y: 0.63)
                    ))
                } else {
                    shape.fill(Color.pitchSelection)
                }
            }
            .overlay {
                if role == .secondary {
                    shape.strokeBorder(Color.pitchRule, lineWidth: 1).allowsHitTesting(false)
                }
            }
            .contentShape(shape)
            .opacity(enabled ? (configuration.isPressed ? 0.88 : 1) : 0.48)
    }
}

/// Read-only metric presentation shared by Monitor and live vocal guidance.
/// In accessibility sizes, the value has the full line instead of forcing
/// CJK labels and numeric values into two narrow columns.
struct PitchMetricRow: View {
    let title: LocalizedStringKey
    let value: Text
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.subheadline).foregroundStyle(Color.pitchMuted)
                    .fixedSize(horizontal: false, vertical: true)
                value.monospacedDigit().font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(title))
            .accessibilityValue(value)
        } else {
            LabeledContent(title) { value.monospacedDigit() }
        }
    }
}

/// Non-scoring playback can stop without a confirmation. The text and
/// standard Stop symbol identify the action even without color.
struct PitchPlaybackStopStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        configuration.label
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .frame(minHeight: 44)
            .foregroundStyle(Color.pitchNegative)
            .background(Color.pitchSurface, in: shape)
            .overlay { shape.strokeBorder(Color.pitchNegative, lineWidth: 1).allowsHitTesting(false) }
            .contentShape(shape)
            .opacity(enabled ? (configuration.isPressed ? 0.82 : 1) : 0.48)
    }
}
