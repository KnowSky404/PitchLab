import SwiftUI
import UniformTypeIdentifiers

/// Same eligibility and canonical representation as a manual Direction exchange.
/// A review is invalidated by any source change, even when counts are unchanged.
@MainActor
struct DirectionFileReview {
    private let rows: [ExchangeRow]
    var webCount: Int { rows.count(where: \.isWeb) }
    var appleCount: Int { rows.count - webCount }

    init(history: HistoryStore) throws {
        rows = try history.transferRows(.exchange)
        guard !rows.isEmpty else { throw ManualError.invalid }
    }

    func confirmedData(history: HistoryStore) throws -> Data {
        guard try history.transferRows(.exchange) == rows else { throw ManualError.conflict }
        return try DirectionExchange.encode(rows)
    }
}

struct DirectionFileExport: View {
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @State private var review: DirectionFileReview?
    @State private var document: HistoryReportDocument?
    @State private var exporting = false
    @State private var failed = false

    var body: some View {
        Button {
            guard phase == .active, !exporting else { return }
            do { review = try DirectionFileReview(history: history) }
            catch { failed = true }
        } label: {
            Label {
                Text("Export Pitch Direction exchange", tableName: "DirectionFileExport")
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
        }
        .disabled(exporting)
        .accessibilityIdentifier("direction-file-export")
        .pitchRow()
        .alert(Text("Export completed Pitch Direction rounds?", tableName: "DirectionFileExport"), isPresented: Binding(
            get: { review != nil }, set: { if !$0 { review = nil } }
        ), presenting: review) { choice in
            Button("Continue to Files") {
                guard phase == .active, !exporting else { return }
                do {
                    document = try HistoryReportDocument(content: choice.confirmedData(history: history), format: .json)
                    exporting = true
                } catch { failed = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: { choice in
            Text("Apple summaries · \(choice.appleCount)\nWeb sessions with full trials · \(choice.webCount)\nIncludes previous imports and completion times. Excludes iCloud scores, Apple trial details, vocals and preferences. Save a new plaintext pitchlab-direction.json file. The destination may sync your copy.",
                 tableName: "DirectionFileExport")
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                      defaultFilename: DirectionExchange.filename) { result in
            if case let .failure(error) = result, (error as? CocoaError)?.code != .userCancelled {
                failed = true
            }
        }
        .alert(Text("Couldn’t export the exchange file", tableName: "DirectionFileExport"), isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Check that completed device or shared rounds are available and unchanged. No history was modified.",
                 tableName: "DirectionFileExport")
        }
        .onChange(of: exporting) { if !exporting { document = nil } }
        .onChange(of: phase) { if phase != .active { review = nil } }
        .onDisappear { review = nil }
    }
}
