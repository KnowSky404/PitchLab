import SwiftUI
import UniformTypeIdentifiers

struct HistoryExport: View {
    @Environment(HistoryStore.self) private var history
    @State private var document: HistoryCSVDocument?
    @State private var presentingExporter = false
    @State private var showingError = false

    var body: some View {
        Section {
            Button {
                export()
            } label: {
                Label("Export training CSV", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("history-export-csv")
            .pitchRow()
        } footer: {
            Text("Exports completed device records only. Shared and iCloud-only records are excluded.")
                .foregroundStyle(Color.pitchMuted)
        }
        .fileExporter(
            isPresented: $presentingExporter, document: document,
            contentType: .commaSeparatedText, defaultFilename: "pitchlab-apple-history"
        ) { result in
            document = nil
            if case let .failure(error) = result,
               (error as? CocoaError)?.code != .userCancelled {
                showingError = true
            }
        }
        .alert("Couldn’t export training history", isPresented: $showingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("No records were changed. Check for completed device rounds and try again.")
        }
    }

    private func export() {
        guard !presentingExporter else { return }
        do {
            let rows = try history.manualRows()
            guard !rows.isEmpty else {
                showingError = true
                return
            }
            document = HistoryCSVDocument(content: HistoryCSV.encode(rows))
            presentingExporter = true
        } catch {
            showingError = true
        }
    }
}

private struct HistoryCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    let content: Data

    init(content: Data) { self.content = content }
    init(configuration: ReadConfiguration) throws {
        // This action only writes a report. Import uses the separate sync workflows.
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: content)
    }
}
