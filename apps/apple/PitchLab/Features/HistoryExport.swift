import SwiftUI
import UniformTypeIdentifiers

struct HistoryExport: View {
    let selection: HistorySelection
    let calendar: Calendar
    let action: (HistoryReportFormat) -> Void

    var body: some View {
        Section {
            Button { action(.csv) } label: {
                Label(selection.isActive ? "Export filtered training CSV" : "Export training CSV", systemImage: "square.and.arrow.up")
            }
            .disabled(selection.isInvalid(in: calendar))
            .accessibilityIdentifier("history-export-csv")
            .pitchRow()
            Button { action(.markdown) } label: {
                Label(selection.isActive ? "Export filtered training Markdown" : "Export training Markdown",
                      systemImage: "doc.text")
            }
            .disabled(selection.isInvalid(in: calendar))
            .accessibilityIdentifier("history-export-markdown")
            .pitchRow()
            Button { action(.json) } label: {
                Label(selection.isActive ? "Export filtered training JSON" : "Export training JSON",
                      systemImage: "curlybraces")
            }
            .disabled(selection.isInvalid(in: calendar))
            .accessibilityIdentifier("history-export-json")
            .pitchRow()
        } footer: {
            Text(selection.isActive
                 ? "Only matching completed Pitch Direction scores on this device are exported. No shared or iCloud-only scores."
                 : "Only completed Pitch Direction scores on this device are exported. No shared or iCloud-only scores.", tableName: "NativeFilters")
                .foregroundStyle(Color.pitchMuted)
        }
    }
}

extension HistoryReportFormat {
    var contentType: UTType {
        switch self {
        case .csv: .commaSeparatedText
        case .json: .json
        case .markdown: UTType(filenameExtension: "md", conformingTo: .plainText) ?? .plainText
        }
    }

    var filename: String {
        switch self {
        case .csv: "pitchlab-apple-history.csv"
        case .json: "pitchlab-apple-history-report.json"
        case .markdown: "pitchlab-apple-history.md"
        }
    }
}

struct HistoryReportDocument: FileDocument {
    static var readableContentTypes: [UTType] { HistoryReportFormat.allReportContentTypes }
    let content: Data
    let format: HistoryReportFormat

    init(content: Data, format: HistoryReportFormat) {
        self.content = content
        self.format = format
    }

    init(configuration: ReadConfiguration) throws {
        // Files export only. Import uses separate validated sync workflows.
        throw CocoaError(.fileReadUnsupportedScheme)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: content)
    }
}

private extension HistoryReportFormat {
    static let allReportContentTypes = [Self.csv.contentType, Self.markdown.contentType, Self.json.contentType]
}
