import CloudKit
import SwiftUI

@main
struct PitchLabApp: App {
    @State private var player = TonePlayer()

    @State private var history = HistoryStore.live()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            PracticeNavigation()
                .environment(player)
                .environment(history)
                .onChange(of: phase, initial: true) {
                    if phase == .active { history.refresh() }
                    if phase == .background { history.suspend() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)) { _ in
                    history.accountChanged()
                }
                .tint(.pitch)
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

    @ViewBuilder var content: some View {
        switch self {
        case .home: HomeView()
        case .training: TrainingView()
        case .history: HistoryView()
        case .settings: SettingsView()
        }
    }
}

private struct PracticeNavigation: View {
    @Environment(\.horizontalSizeClass) private var size
    @State private var selection: SectionID = .home
    @State private var visibility: NavigationSplitViewVisibility = .all

    @AppStorage("language") private var language = "zh-Hans"

    var body: some View {
        navigation
            .environment(\.locale, Locale(identifier: language))
            .id(language)
    }

    @ViewBuilder private var navigation: some View {
        if size == .regular {
            NavigationSplitView(columnVisibility: $visibility) {
                let selected = Binding<SectionID?>(
                    get: { selection }, set: { if let value = $0 { selection = value } }
                )
                List(SectionID.allCases, selection: selected) { section in
                    NavigationLink(value: section) { Label(section.title, systemImage: section.symbol) }
                        .accessibilityIdentifier(section.rawValue)
                        .tag(section)
                }
                .navigationTitle("PitchLab")
            } detail: {
                NavigationStack { selection.content }
                    .id(selection)
            }
        } else {
            TabView(selection: $selection) {
                ForEach(SectionID.allCases) { section in
                    Tab(section.title, systemImage: section.symbol, value: section) {
                        NavigationStack { section.content }
                    }
                }
            }
        }
    }
}

extension Color {
    static let pitch = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.34, green: 0.86, blue: 0.76, alpha: 1)
            : UIColor(red: 0, green: 0.40, blue: 0.36, alpha: 1)
    })
}
