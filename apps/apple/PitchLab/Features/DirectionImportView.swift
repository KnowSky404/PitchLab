import SwiftUI
import UniformTypeIdentifiers

struct DirectionImportView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @State private var picking = false
    @State private var generation = UUID()
    @State private var expectingSelection = false
    @State private var reading: Task<Void, Never>?
    @State private var review: DirectionImportReview?
    @State private var message: LocalizedStringKey?

    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    private var title: Text { Text("Import Pitch Direction", tableName: "DirectionImport") }

    var body: some View {
        Form {
            if topTabs {
                title.font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow()
                    .accessibilityIdentifier("direction-import-heading")
            }
            Section {
                Text("Choose one pitchlab-direction.json exchange file. Training reports and ordinary Apple or Web backups cannot be imported here.", tableName: "DirectionImport")
                Text("Only confirmed new rounds enter Shared Pitch Direction. They stay out of iCloud history and native trends. Future manual exchange uploads can include them.", tableName: "DirectionImport")
            }
            .pitchRow()
            if let message {
                Text(message, tableName: "DirectionImport")
                    .accessibilityIdentifier("direction-import-notice")
                    .pitchRow()
            }
            if let review {
                Section {
                    Text("Apple summaries · \(review.appleCount)", tableName: "DirectionImport")
                    Text("Web sessions with full trials · \(review.webCount)", tableName: "DirectionImport")
                    Text("Already present · \(review.duplicates)", tableName: "DirectionImport")
                    Text("New rounds · \(review.additions)", tableName: "DirectionImport")
                    Text("Import this reviewed copy? Existing rounds will not be replaced.", tableName: "DirectionImport")
                    if review.additions > 0 {
                        Button { confirm(review) } label: {
                            Text("Add new rounds", tableName: "DirectionImport")
                        }
                        .accessibilityIdentifier("direction-import-confirm")
                    }
                    Button("Cancel", role: .cancel) { cancel() }
                }
                .pitchRow()
            } else if reading != nil {
                ProgressView()
                Button("Cancel", role: .cancel) { cancel() }.pitchRow()
            } else {
                Button {
                    generation = UUID()
                    message = nil
                    expectingSelection = true
                    picking = true
                } label: {
                    Text("Choose exchange file", tableName: "DirectionImport")
                }
                .accessibilityIdentifier("direction-import-open")
                .pitchRow()
            }
        }
        .pitchListPage()
        .navigationTitle(topTabs ? Text(verbatim: "") : title)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { selected in
            guard phase == .active, expectingSelection else { return }
            expectingSelection = false
            switch selected {
            case let .success(url): prepare(url)
            case .failure: message = "Couldn’t read this selection. Choose a valid exchange file."
            }
        }
        .onChange(of: phase) { if phase != .active { cancel() } }
        .onDisappear { cancel() }
    }

    private func prepare(_ url: URL) {
        guard reading == nil, review == nil else { return }
        let ticket = generation
        reading = Task {
            defer { if ticket == generation { reading = nil } }
            do {
                let rows = try await DirectionFileInput.load(url)
                guard ticket == generation, phase == .active, !Task.isCancelled else { return }
                review = try DirectionImportReview(rows: rows, history: history)
            } catch {
                guard ticket == generation, !Task.isCancelled else { return }
                message = "Check the exchange format, size and conflicting IDs. No rounds were imported."
            }
        }
    }

    private func confirm(_ plan: DirectionImportReview) {
        guard phase == .active, review != nil else { return }
        defer { review = nil }
        do {
            try plan.confirm(history: history)
            message = "Added to Shared Pitch Direction in History."
        } catch ManualError.uncertain {
            message = "Couldn’t verify the saved copy. Reopen the app and check History before retrying."
        } catch {
            message = "Couldn’t add these rounds. Check local storage and preview again."
        }
    }

    private func cancel() {
        generation = UUID()
        reading?.cancel()
        reading = nil
        expectingSelection = false
        picking = false
        review = nil
        message = nil
    }
}
