#if DEBUG && PITCHLAB_CLOUDKIT && !targetEnvironment(simulator)
import CloudKit
#endif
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
                #if DEBUG && PITCHLAB_CLOUDKIT && !targetEnvironment(simulator)
                .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)) { _ in
                    history.accountChanged()
                }
                #endif
                .tint(.pitch)
        }
    }
}
