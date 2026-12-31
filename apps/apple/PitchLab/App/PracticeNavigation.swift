import SwiftUI

enum PitchAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .system: "Match system"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private enum SectionID: String, CaseIterable, Identifiable {
    case home, training, history, settings
    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .home: "Home"
        case .training: "Training"
        case .history: "History"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .training: "headphones"
        case .history: "clock"
        case .settings: "gearshape"
        }
    }

    @MainActor @ViewBuilder func content(openHistory: @escaping () -> Void) -> some View {
        switch self {
        case .home: HomeView(openHistory: openHistory)
        case .training: TrainingView()
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }
}

/// A window-local lease: a visible active exercise may request Focus;
/// leaving or completing releases only its own lease. This is presentation
/// state and never controls playback, scoring, or persistence.
@MainActor @Observable
final class PracticeFocus {
    private(set) var owner: UUID?

    func acquire(_ id: UUID) { owner = id }
    func release(_ id: UUID) { if owner == id { owner = nil } }
}

struct PracticeNavigation: View {
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("appearance") private var appearance = PitchAppearance.system
    @State private var selection: SectionID = .home
    @State private var focus = PracticeFocus()
    @AppStorage("language") private var language = "zh-Hans"

    private var usesTopTabs: Bool {
        // The system's horizontal size class reflects split-view and window
        // width. Compact iPad and iPhone keep the platform's bottom tabs.
        UIDevice.current.userInterfaceIdiom == .pad && size == .regular
    }

    var body: some View {
        VStack(spacing: 0) {
            if usesTopTabs && focus.owner == nil { SectionCapsule(selection: $selection) }
            // Keep TabView and each NavigationStack at a stable identity as
            // the size class, language and appearance change.
            TabView(selection: $selection) {
                ForEach(SectionID.allCases) { section in
                    Tab(value: section) {
                        NavigationStack {
                            section.content(openHistory: { selection = .history })
                        }
                        .toolbarVisibility(usesTopTabs || focus.owner != nil ? .hidden : .visible, for: .tabBar)
                    } label: {
                        // Use the public Label style as an icon-first request.
                        // The native tab system can retain the localized title,
                        // especially for accessibility, without private UIKit APIs.
                        Label(section.title, systemImage: section.symbol)
                            .labelStyle(.iconOnly)
                            .accessibilityLabel(Text(section.title))
                    }
                }
            }
            .tabViewStyle(.tabBarOnly)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.pitchPage.ignoresSafeArea())
        .preferredColorScheme(appearance.scheme)
        .environment(\.locale, Locale(identifier: language))
        .environment(focus)
    }
}

private struct SectionCapsule: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var type
    @Binding var selection: SectionID

    var body: some View {
        capsule
            .frame(maxWidth: type.isAccessibilitySize ? 660 : 350)
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("primary-navigation")
    }

    @ViewBuilder private var capsule: some View {
        if #available(iOS 26.0, *), !reduceTransparency, !type.isAccessibilitySize {
            buttons.glassEffect(.regular, in: .capsule)
        } else {
            buttons
                .background(Color.pitchSurface, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.pitchRule, lineWidth: 1).allowsHitTesting(false) }
        }
    }

    private var buttons: some View {
        HStack(spacing: 4) {
            ForEach(SectionID.allCases) { section in
                let selected = selection == section
                Button {
                    selection = section
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: section.symbol)
                            .font(.system(size: 22, weight: selected ? .semibold : .medium))
                            .accessibilityHidden(true)
                        if type.isAccessibilitySize {
                            Text(section.title)
                                .font(.caption.weight(.medium))
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .foregroundStyle(selected ? Color.pitch : Color.pitchInk)
                    .frame(minWidth: 44, maxWidth: .infinity, minHeight: 48)
                    .padding(.vertical, type.isAccessibilitySize ? 4 : 0)
                    .contentShape(Rectangle())
                }
                .buttonStyle(CapsuleTabStyle(selected: selected))
                .accessibilityLabel(Text(section.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(section.rawValue)
            }
        }
        .padding(5)
    }
}

private struct CapsuleTabStyle: ButtonStyle {
    let selected: Bool
    @Environment(\.isFocused) private var focused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                if selected || configuration.isPressed {
                    Capsule().fill(Color.pitchSelection)
                }
            }
            .overlay {
                if focused || selected {
                    Capsule().strokeBorder(Color.pitch, lineWidth: focused ? 2 : 1)
                        .allowsHitTesting(false)
                }
            }
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
