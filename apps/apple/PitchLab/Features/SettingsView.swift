import SwiftUI

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = PitchAppearance.system
    @AppStorage("language") private var language = "zh-Hans"
    @AppStorage("solfege") private var showSolfege = true
    @AppStorage("volume") private var volume = 0.35

    // UIKit navigation titles otherwise resolve using the system language.
    // This is the same explicit resource selection used by Explorer keyboard
    // labels and exported reports; preserve the existing navigation identity.
    private var localizedTitle: String {
        let strings = Bundle.main.url(forResource: language, withExtension: "lproj")
            .flatMap(Bundle.init(url:)) ?? .main
        return String(localized: "Settings", bundle: strings)
    }

    var body: some View {
        Form {
            Section("Language") {
                Picker("Language", selection: $language) {
                    Text(verbatim: "简体中文").tag("zh-Hans")
                    Text(verbatim: "English").tag("en")
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("language")
                .pitchRow()
            }
            Section {
                LabeledContent("Reference tone level") {
                    Text(volume, format: .percent.precision(.fractionLength(0)))
                }
                .listRowSeparator(.hidden)
                .pitchRow()
                Slider(value: $volume, in: 0.01...1, step: 0.01) {
                    Text("Reference tone level")
                } minimumValueLabel: {
                    Image(systemName: "speaker.wave.1")
                } maximumValueLabel: {
                    Image(systemName: "speaker.wave.3")
                }
                .accessibilityValue(Text(volume, format: .percent.precision(.fractionLength(0))))
                .pitchRow()
                SettingsReferencePreview(volume: volume)
                    .pitchRow()
            } header: {
                Text("Playback")
            } footer: {
                Text("This changes the tone signal only. Start with low device volume. Stop if listening feels uncomfortable.")
            }
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(PitchAppearance.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("appearance")
                .pitchRow()
            }
            Section("Tone Explorer") {
                Toggle("Show solfège", isOn: $showSolfege)
                    .accessibilityIdentifier("show-solfege")
                    .pitchRow()
            }
            DirectionPracticeSettings()
            HistorySettings()
            Section {
                NavigationLink {
                    ManualSyncView()
                } label: {
                    Label("Manual sync", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier("manual-sync")
                .pitchRow()
                NavigationLink {
                    ManualSyncView(scope: .exchange)
                } label: {
                    Label("Exchange with Web", systemImage: "arrow.left.arrow.right")
                }
                .accessibilityIdentifier("direction-exchange")
                .pitchRow()
                DirectionFileExport()
                NavigationLink {
                    DirectionImportView()
                } label: {
                    Label {
                        Text("Import Pitch Direction", tableName: "DirectionImport")
                    } icon: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
                .accessibilityIdentifier("direction-file-import")
                .pitchRow()
                NavigationLink {
                    WebFileInspectionView()
                } label: {
                    Label {
                        Text("Check Web file", tableName: "WebInspection")
                    } icon: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                }
                .accessibilityIdentifier("web-file-check")
                .pitchRow()
                NavigationLink {
                    WebRestoreView()
                } label: {
                    Label {
                        Text("Restore Web rounds", tableName: "WebRestore")
                    } icon: {
                        Image(systemName: "tray.and.arrow.down")
                    }
                }
                .accessibilityIdentifier("web-restore")
                .pitchRow()
                NavigationLink {
                    AppleBackupFilesView()
                } label: {
                    Label {
                        Text("Apple score backups", tableName: "AppleBackupFiles")
                    } icon: { Image(systemName: "doc.badge.clock") }
                }
                .accessibilityIdentifier("apple-backups")
                .pitchRow()
                NavigationLink {
                    FilesBackupView()
                } label: {
                    Label { Text("Backup and restore", tableName: "FilesBackup") }
                        icon: { Image(systemName: "externaldrive") }
                }
                .accessibilityIdentifier("files-backups")
                .pitchRow()
            }
            Section {
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                    .pitchRow()
                LabeledContent("Tuning", value: "A4 = 440 Hz")
                    .pitchRow()
                LabeledContent("License", value: "MIT")
                    .pitchRow()
                Link(destination: URL(string: "https://github.com/KnowSky404/PitchLab")!) {
                    Label("View project on GitHub", systemImage: "arrow.up.right.square")
                }
                .pitchRow()
            } header: {
                Text("About PitchLab")
            } footer: {
                Text("Pitch Monitor and vocal exercises use the microphone only after Start. Audio is never saved or sent.")
            }
        }
        .pitchListPage()
        .navigationTitle(Text(verbatim: localizedTitle))
    }
}

private struct SettingsReferencePreview: View {
    @Environment(TonePlayer.self) private var player
    @Environment(\.scenePhase) private var phase
    let volume: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if player.audition == .playing {
                Button {
                    player.stopAudition()
                } label: {
                    Label {
                        Text("Stop A4", tableName: "SettingsReference")
                    } icon: {
                        Image(systemName: "stop.fill")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("settings-stop-a4")
            } else {
                Button {
                    guard phase == .active else { return }
                    player.auditionA4(volume: volume)
                } label: {
                    Label {
                        Text("Play A4 (440 Hz)", tableName: "SettingsReference")
                    } icon: {
                        Image(systemName: "play.fill")
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .disabled(phase != .active || player.isPlaying)
                .accessibilityIdentifier("settings-play-a4")
            }
            if player.audition == .failed {
                Label("Playback failed. Check your audio output and try again.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.pitchNegative)
                    .accessibilityIdentifier("settings-a4-error")
            }
        }
        .onDisappear { player.stopAudition() }
        .onChange(of: volume) { player.stopAudition() }
        .onChange(of: phase) { if phase != .active { player.stopAudition() } }
    }
}
