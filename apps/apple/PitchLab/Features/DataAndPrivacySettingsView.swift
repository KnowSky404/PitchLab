import SwiftUI

/// Storage and account actions are distinct from everyday practice settings.
/// This form owns presentation only; the existing review/confirm destinations
/// and history stores continue to own all operations.
struct DataAndPrivacySettingsView: View {
    var body: some View {
        Form {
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
            } header: {
                Text("Sync and exchange")
            }
            Section {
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
            } header: {
                Text("Files and imports")
            }
            Section {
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
            } header: {
                Text("Backups")
            }
            Section {
                NavigationLink {
                    LocalClearView()
                } label: {
                    Label { Text("Clear local training data", tableName: "LocalClear") }
                        icon: { Image(systemName: "trash") }
                }
                .accessibilityIdentifier("clear-training")
                .pitchRow()
            } header: {
                Text("Local data")
            }
        }
        .pitchListPage()
        .pitchNavigationTitle("Data and privacy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
