import SwiftUI
import UniformTypeIdentifiers

struct AppleBackupFilesView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var review: HistoryStore.AppleFileReview?
    @State private var reading: Task<Void, Never>?
    @State private var request: UUID?
    @State private var picking = false
    @State private var exporting = false
    @State private var document: HistoryReportDocument?
    @State private var notice: LocalizedStringKey?
    @State private var visible = false

    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    private var title: Text { Text("Apple score backups", tableName: "AppleBackupFiles") }
    private var active: Bool { visible && phase == .active && history.webRestoreToken != nil }

    var body: some View {
        let ticket = request
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.webRestoreToken == nil {
                Text("Requires local history with iCloud sync off and verified storage. Reopen the app if storage is unavailable.", tableName: "AppleBackupFiles").pitchRow()
            } else {
                if let notice {
                    Text(notice, tableName: "AppleBackupFiles").accessibilityIdentifier("apple-file-notice").pitchRow()
                }
                if let review { preview(review) }
                else if reading != nil {
                    ProgressView().pitchRow()
                    Button("Cancel", role: .cancel) { if ticket == request { reset() } }.pitchRow()
                } else {
                    Section {
                        Button {
                            guard active, !exporting, request == nil else { return }
                            reset()
                            do { review = try history.reviewAppleFile(vocals: vocals) }
                            catch ManualError.tooLarge { notice = "Apple backups support up to 5,000 scores and 950,000 bytes, including the merged result." }
                            catch { notice = "No verified scores available for backup." }
                        } label: { Text("Review backup", tableName: "AppleBackupFiles") }
                        .disabled(!history.hasDeviceHistory)
                        .accessibilityIdentifier("apple-file-backup")
                        Button {
                            guard active, !exporting else { return }
                            reset()
                            let id = UUID()
                            request = id
                            #if DEBUG && targetEnvironment(simulator)
                            let environment = ProcessInfo.processInfo.environment
                            if UUID(uuidString: environment["PITCHLAB_TEST_HISTORY"] ?? "") != nil,
                               let sample = environment["PITCHLAB_TEST_APPLE_BACKUP"] {
                                inspect(Data(sample.utf8), ticket: id)
                                return
                            }
                            #endif
                            picking = true
                        } label: { Text("Choose a backup to restore", tableName: "AppleBackupFiles") }
                        .accessibilityIdentifier("apple-file-choose")
                    } footer: {
                        Text("Only pitchlab-apple-history.json v1. Completed Pitch Direction scores, including previous imports. Excludes answers, shared and iCloud records, voice data and settings. Reports and Web backups are incompatible.", tableName: "AppleBackupFiles")
                    }
                    .disabled(exporting || picking)
                    .pitchRow()
                }
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            guard let ticket, ticket == request, active, reading == nil else { return }
            guard case let .success(files) = result, files.count == 1, let file = files.first else {
                reset()
                notice = "Couldn’t verify this backup. Check the file, IDs and storage."
                return
            }
            reading = Task {
                do { inspect(try await DirectionFileInput.selectedBytes(file), ticket: ticket) }
                catch {
                    guard active, request == ticket, !Task.isCancelled else { return }
                    reset()
                    notice = "Couldn’t verify this backup. Check the file, IDs and storage."
                }
            }
        } onCancellation: {
            if request == ticket { reset() }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: ManualBackup.filename) { result in
            if case let .failure(error) = result, (error as? CocoaError)?.code != .userCancelled {
                notice = "Couldn’t save this backup. Check the destination before trying again."
            }
        }
        .onChange(of: exporting) { if !exporting { document = nil } }
        .onAppear { visible = true }
        .onDisappear { visible = false; reset() }
        .onChange(of: phase) { if phase != .active { reset() } }
        .onChange(of: history.webRestoreToken) { reset() }
    }

    private func inspect(_ data: Data, ticket: UUID) {
        guard active, request == ticket, !Task.isCancelled else { return }
        request = nil
        reading = nil
        do { review = try history.reviewAppleFile(data, vocals: vocals) }
        catch ManualError.tooLarge { notice = "Apple backups support up to 5,000 scores and 950,000 bytes, including the merged result." }
        catch { notice = "Couldn’t verify this backup. Check the file, IDs and storage." }
    }

    private func preview(_ plan: HistoryStore.AppleFileReview) -> some View {
        Section {
            Text("Apple summaries · \(plan.count)", tableName: "DirectionImport")
                .accessibilityIdentifier("apple-file-count")
            if plan.restoring {
                Text("New rounds · \(plan.additions)", tableName: "DirectionImport")
                    .accessibilityIdentifier("apple-file-new")
                Text("Already present · \(plan.duplicates)", tableName: "DirectionImport")
                Text("New scores join device history and can affect Home, reports and later manual uploads. Existing scores stay unchanged. No automatic iCloud upload or bulk undo.", tableName: "AppleBackupFiles")
            } else {
                Text("Includes score IDs and completion dates in plaintext. Save a new file. Your Files destination may sync a copy.", tableName: "AppleBackupFiles")
            }
            if !plan.restoring || plan.additions > 0 {
                Button { confirm(plan) } label: {
                    if plan.restoring { Text("Add new scores", tableName: "AppleBackupFiles") }
                    else { Text("Continue to Files") }
                }
                .accessibilityIdentifier("apple-file-confirm")
            }
            Button("Cancel", role: .cancel) { if plan.id == review?.id { reset() } }
                .accessibilityIdentifier("apple-file-cancel")
        }
        .pitchRow()
        .privacySensitive()
    }

    private func confirm(_ plan: HistoryStore.AppleFileReview) {
        guard active, review?.id == plan.id, !exporting else { return }
        review = nil
        do {
            if let data = try history.confirmAppleFile(plan, vocals: vocals) {
                document = HistoryReportDocument(content: data, format: .json)
                exporting = true
            } else { notice = "Added new scores to device history." }
        } catch { notice = "Couldn’t verify the operation. Reopen History and check before retrying." }
    }

    private func reset() {
        request = nil
        reading?.cancel()
        reading = nil
        picking = false
        review = nil
        notice = nil
    }
}
