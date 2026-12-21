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
        case .training: "music.note.list"
        case .history: "clock"
        case .settings: "gearshape"
        }
    }

    @MainActor @ViewBuilder var content: some View {
        switch self {
        case .home: HomeView()
        case .training: TrainingView()
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }
}

struct PracticeNavigation: View {
    @Environment(\.horizontalSizeClass) private var size
    @AppStorage("appearance") private var appearance = PitchAppearance.system
    @State private var selection: SectionID = .home
    @AppStorage("language") private var language = "zh-Hans"

    private var usesTopTabs: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && size == .regular
    }

    var body: some View {
        // The same tab roots remain present when the window changes size.
        TabView(selection: $selection) {
            ForEach(SectionID.allCases) { section in
                Tab(section.title, systemImage: section.symbol, value: section) {
                    NavigationStack { section.content }
                        .toolbarVisibility(usesTopTabs ? .hidden : .visible, for: .tabBar)
                }
            }
        }
        .tabViewStyle(.tabBarOnly)
        .safeAreaInset(edge: .top, spacing: 0) {
            if usesTopTabs {
                TopTabCapsule(selection: $selection)
            }
        }
        .preferredColorScheme(appearance.scheme)
        .environment(\.locale, Locale(identifier: language))
        .id(language)
    }
}

private struct TopTabCapsule: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Binding var selection: SectionID

    var body: some View {
        ViewThatFits(in: .horizontal) {
            buttons
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 16)
            ScrollView(.horizontal) {
                buttons
                    .padding(.horizontal, 16)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    @ViewBuilder private var buttons: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            // Only one glass surface: selection remains a color/shape inside it.
            tabButtons(glass: true)
                .glassEffect(.regular.tint(.pitch.opacity(0.13)).interactive(), in: .capsule)
                // Keep ink/color variations behind the system glass even at
                // scroll rest; the top inset otherwise samples a flat page.
                .background {
                    Capsule()
                        .fill(.linearGradient(
                            colors: [Color.pitch.opacity(0.20), .clear, Color.pitch.opacity(0.09)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
        } else {
            tabButtons(glass: false)
                .background(Color.pitchSurface, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.pitchRule, lineWidth: 1).allowsHitTesting(false) }
        }
    }

    private func tabButtons(glass: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(SectionID.allCases) { section in
                let selected = selection == section
                Button {
                    selection = section
                } label: {
                    Text(section.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.pitch : Color.pitchInk)
                        .padding(.horizontal, 18)
                        .frame(minWidth: 44, minHeight: 44)
                        .background {
                            if selected {
                                Capsule().fill(glass ? Color.pitch.opacity(0.13) : Color.pitchSelection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier(section.rawValue)
            }
        }
        .padding(4)
    }
}
