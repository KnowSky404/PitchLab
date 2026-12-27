#if !targetEnvironment(simulator) && ((DEBUG && PITCHLAB_CLOUDKIT) || (!DEBUG && PITCHLAB_CLOUDKIT_TESTFLIGHT))
import CloudKit
#endif
import SwiftUI

@main
struct PitchLabApp: App {
    @State private var vocals = VocalHistory.live()
    @State private var player = TonePlayer()
    @AppStorage("volume") private var volume = 0.35

    @State private var history = HistoryStore.live()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            PracticeNavigation()
                .environment(player)
                .environment(history)
                .environment(vocals)
                .onChange(of: volume) { player.invalidateSchedule() }
                .onChange(of: phase, initial: true) {
                    if phase != .active { player.invalidateSchedule() }
                    if phase == .active { history.refresh() }
                    if phase == .background { history.suspend() }
                }
                #if !targetEnvironment(simulator) && ((DEBUG && PITCHLAB_CLOUDKIT) || (!DEBUG && PITCHLAB_CLOUDKIT_TESTFLIGHT))
                .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: DispatchQueue.main)) { _ in
                    history.accountChanged()
                }
                #endif
                .tint(.pitch)
        }
    }
}
