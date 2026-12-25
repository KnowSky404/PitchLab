import SwiftUI
import UniformTypeIdentifiers

struct WebRestoreView: View {
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var width
    @State private var picking = false
    @State private var request: UUID?
    @State private var reading: Task<Void, Never>?
    @State private var review: WebRestoreReview?
    @State private var undo: WebRestoreRemoval?
    @State private var removal: WebRestoreRemoval?
    @State private var message: LocalizedStringKey?

    var body: some View {
        let topTabs = UIDevice.current.userInterfaceIdiom == .pad && width == .regular
        let title = Text("Restore Web rounds", tableName: "WebRestore")
        Form {
            if topTabs { title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.webRestoreToken != nil {
                if let review {
                    preview(review)
                } else if reading != nil {
                    ProgressView().pitchRow()
                    Button("Cancel", role: .cancel) { clear() }.pitchRow()
                } else {
                    if let message {
                        Text(message, tableName: "WebRestore").accessibilityIdentifier("restore-notice").pitchRow()
                    }
                    if let undo {
                        Button { removal = undo } label: {
                            Text("Undo this restore", tableName: "WebRestore")
                        }
                        .accessibilityIdentifier("restore-undo")
                        .pitchRow()
                    }
                    Section {
                        Text("Choose a Web v1 or v2 sync backup containing only completed Pitch Direction rounds. History exports and vocal records are unsupported.", tableName: "WebRestore")
                        Text("Choose a local copy. A Files provider may download the selected document.", tableName: "WebInspection")
                        Button {
                            clear()
                            request = UUID()
                            picking = true
                        } label: {
                            Text("Choose Web backup", tableName: "WebRestore")
                        }
                        .accessibilityIdentifier("restore-open")
                    }
                    .pitchRow()
                    if !history.restoredWeb.isEmpty { localRounds }
                }
            } else if history.restoreError {
                Text("Restored Web rounds could not be verified. Keep your backup and reopen the app.", tableName: "WebRestore")
                    .pitchRow()
            } else {
                Text("Restoring requires healthy local storage and iCloud sync to be off. No Web backup will be applied.", tableName: "WebRestore")
                    .pitchRow()
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { selection in
            guard let ticket = request, let token = history.webRestoreToken, phase == .active, reading == nil else { return }
            guard case let .success(url) = selection else { clear(); return }
            prepare(url, ticket: ticket, token: token)
        }
        .alert(Text("Remove these local copies?", tableName: "WebRestore"), isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }
        ), presenting: removal) { plan in
            Button(role: .destructive) { remove(plan) } label: {
                Text("Remove local copies", tableName: "WebRestore")
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Only the selected restored rounds will be removed. Your backup and other records stay unchanged.", tableName: "WebRestore")
        }
        .onChange(of: phase) { if phase != .active { clear() } }
        .onChange(of: history.webRestoreToken) { clear() }
        .onDisappear { clear() }
    }

    private func preview(_ plan: WebRestoreReview) -> some View {
        Section {
            Text(plan.source.inspection.format == .backupV1 ? "Web v1 backup with settings" : "Web v2 backup with settings", tableName: "WebInspection")
                .font(.headline)
            Text("Practice sessions · \(plan.source.inspection.practices)", tableName: "WebInspection")
            Text("Assessments · \(plan.source.inspection.assessments)", tableName: "WebInspection")
            Text("Already present · \(plan.duplicates)", tableName: "DirectionImport")
                .accessibilityIdentifier("restore-duplicates")
            Text("New rounds · \(plan.additions)", tableName: "DirectionImport")
                .accessibilityIdentifier("restore-new")
            Text("Save full trials on this device only. Settings, existing rounds and trends stay unchanged. These copies never enter iCloud or manual transfers.", tableName: "WebRestore")
            if plan.additions > 0 {
                Button { confirm(plan) } label: {
                    Text("Restore new rounds locally", tableName: "WebRestore")
                }
                .accessibilityIdentifier("restore-confirm")
            }
            Button("Cancel", role: .cancel) { clear() }
                .accessibilityIdentifier("restore-cancel")
        }
        .pitchRow()
    }

    private var localRounds: some View {
        Section {
            ForEach(history.restoredWeb.sorted { $0.completedAt > $1.completedAt }) { row in
                NavigationLink {
                    HistoryDetailView(source: .restored(row.id))
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.mode == .practice ? "Practice" : "Assessment").font(.headline)
                        Text(row.completedAt, format: .dateTime.year().month().day().hour().minute())
                        Text("\(row.level) cents")
                        Text(verbatim: "\(row.correct) / \(row.total)").monospacedDigit()
                    }
                }
                .accessibilityIdentifier("restored-row")
                .swipeActions {
                    Button(role: .destructive) {
                        removal = try? WebRestoreRemoval(row: row, history: history)
                    } label: {
                        Text("Remove copy", tableName: "WebRestore")
                    }
                }
            }
        } header: {
            Text("Restored Web rounds on this device", tableName: "WebRestore")
        }
        .pitchRow()
    }

    private func prepare(_ url: URL, ticket: UUID, token: UUID) {
        reading = Task {
            defer { if request == ticket { reading = nil; request = nil } }
            do {
                let source = try await WebRestoreSource.read(url)
                guard request == ticket, phase == .active, !Task.isCancelled else { return }
                review = try WebRestoreReview(source: source, history: history, token: token)
            } catch {
                guard request == ticket, phase == .active, !Task.isCancelled else { return }
                message = "Cannot restore this backup. Check its format, size, storage and conflicting IDs."
            }
        }
    }

    private func confirm(_ plan: WebRestoreReview) {
        guard phase == .active, review != nil else { return }
        review = nil
        do {
            undo = try plan.confirm(in: history)
            message = "Saved to restored Web rounds in History. Swipe a round to remove its local copy."
        } catch {
            message = "Could not verify this change. Check History before trying again."
        }
    }

    private func remove(_ plan: WebRestoreRemoval) {
        guard phase == .active else { return }
        undo = nil
        do {
            try plan.confirm(in: history)
            message = "Removed local copies."
        } catch {
            message = "Could not verify this change. Check History before trying again."
        }
    }

    private func clear() {
        request = nil
        reading?.cancel()
        reading = nil
        picking = false
        review = nil
        removal = nil
        undo = nil
        message = nil
    }
}
