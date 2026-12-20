import SwiftUI
import UniformTypeIdentifiers

struct HistoryExport: View {
    let selection: HistorySelection
    let calendar: Calendar
    let action: () -> Void

    var body: some View {
        Section {
            Button(action: action) {
                Label(selection.isActive ? "Export filtered training CSV" : "Export training CSV", systemImage: "square.and.arrow.up")
            }
            .disabled(selection.isInvalid(in: calendar))
            .accessibilityIdentifier("history-export-csv")
            .pitchRow()
        } footer: {
            Text(selection.isActive
                 ? "Exports matching completed device records only. Shared and iCloud-only records are excluded."
                 : "Exports completed device records only. Shared and iCloud-only records are excluded.")
                .foregroundStyle(Color.pitchMuted)
        }
    }
}

struct HistoryCSVDocument: FileDocument {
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
