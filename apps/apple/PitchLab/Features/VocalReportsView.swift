import PitchLabCore
import SwiftUI

struct VocalReportsView: View {
    @Environment(VocalHistory.self) private var history
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var zone
    @Environment(\.horizontalSizeClass) private var width
    private var topTabs: Bool { UIDevice.current.userInterfaceIdiom == .pad && width == .regular }
    @Environment(\.scenePhase) private var scene
    private struct Review: Identifiable {
        let id = UUID()
        let revision: UUID
        let result: VocalPerformance
    }

    @State private var review: Review?
    @State private var comparisonFailed = false
    @State private var generation = UUID()

    @State private var selection = VocalSelection()
    @State private var format = VocalReport.Format.json
    @State private var expanded = false
    @State private var preview: Preview?
    @State private var document: HistoryReportDocument?
    @State private var exporting = false
    @State private var exportError = false
    @State private var exportLease: VocalHistory.ExportLease?

    private struct Preview {
        let revision: UUID
        let rows: [VocalSummary]
        let format: VocalReport.Format
    }

    private var localCalendar: Calendar {
        var value = calendar
        value.timeZone = zone
        return value
    }

    var body: some View {
        // Observe the presentation identity in the body. Reading it only
        // inside a deferred sheet closure can capture the pre-tap state.
        let reviewID = review?.id
        let rows = selection.rows(history.summaries, calendar: localCalendar)
        List {
            if topTabs { Text("Vocal reports").font(.title.bold()).accessibilityAddTraits(.isHeader).pitchRow() }
            if history.failed {
                Text("Vocal summaries are unavailable. No records were replaced.").pitchRow()
            } else {
                filters
                if selection.dates.isInvalid(in: localCalendar) {
                    Text("The start date must be on or before the end date.").pitchRow()
                } else if rows.isEmpty {
                    Text("No records match these filters.")
                        .accessibilityIdentifier("vocal-empty")
                        .pitchRow()
                } else {
                    comparisonEntry
                        .disabled(reviewID != nil || preview != nil || exporting)
                    reportOptions(rows)
                    Section("Saved sessions") {
                        ForEach(rows) { row in
                            DisclosureGroup {
                                VocalSummaryView(summary: row)
                                Button("Export this session as JSON") {
                                    preview = Preview(revision: history.revision, rows: [row], format: .json)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("vocal-single")
                                DeleteVocalSummaryButton(summary: row)
                                    .disabled(preview != nil || exporting)
                            } label: {
                                sessionLabel(row)
                            }
                            .accessibilityIdentifier("vocal-session")
                            .pitchRow()
                        }
                    }
                }
            }
        }
        .pitchListPage()
        .sheet(item: $review) { item in
            if scene == .active && history.revision == item.revision && !history.failed && reviewID == item.id {
                VocalPerformanceView(data: item.result)
            }
        }
        .onChange(of: selection) { closeComparison() }
        .onChange(of: localCalendar) { closeComparison() }
        .onChange(of: scene) { if scene != .active { closeComparison() } }
        .onChange(of: history.revision) { closeComparison() }
        .onDisappear { closeComparison() }
        .navigationTitle(topTabs ? Text(verbatim: "") : Text("Vocal reports"))
        .navigationBarTitleDisplayMode(.inline)
        .alert("Export saved vocal results?", isPresented: Binding(
            get: { preview != nil }, set: { if !$0 { preview = nil } }
        ), presenting: preview) { choice in
            Button("Continue to Files") { export(choice) }
            Button("Cancel", role: .cancel) {}
        } message: { choice in
            Text("Selected sessions · \(choice.rows.count) · \(choice.format.filename). Includes completion times and derived results. The Files destination may sync your copy.")
        }
        .fileExporter(
            isPresented: $exporting, document: document,
            contentType: document?.format.contentType ?? .json,
            defaultFilename: documentName
        ) { result in
            if case let .failure(error) = result, (error as? CocoaError)?.code != .userCancelled {
                exportError = true
            }
        }
        .onChange(of: exporting) {
            // A cancellation may dismiss Files without a completion callback.
            if !exporting {
                exportLease = nil
                document = nil
            }
        }
        .alert("Couldn’t export training history", isPresented: $exportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("No records were changed. Check the filters and completed device rounds before retrying.")
        }
    }

    @ViewBuilder private var comparisonEntry: some View {
        let revision = history.revision
        let filters = selection
        let token = generation
        Button {
            guard scene == .active, token == generation, selection == filters, review == nil, preview == nil, !exporting else { return }
            do {
                let data = try history.performance(selection: filters, calendar: localCalendar, revision: revision)
                review = Review(revision: revision, result: data)
                comparisonFailed = false
            } catch { comparisonFailed = true }
        } label: {
            Label {
                Text("Compare filtered sessions", tableName: "VocalConditions")
            } icon: { Image(systemName: "chart.bar.xaxis") }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("vocal-performance")
        .pitchRow()
        if comparisonFailed {
            Text("Couldn’t verify all saved fields. No comparison is available.", tableName: "VocalConditions")
                .foregroundStyle(Color.pitchNegative).pitchRow()
        }
    }

    private func closeComparison() {
        generation = UUID()
        review = nil
        comparisonFailed = false
    }

    @State private var documentName = ""

    private func export(_ choice: Preview) {
        guard !exporting else { return }
        do {
            let lease = try history.beginExport(reviewedAt: choice.revision, rows: choice.rows)
            let bytes = try VocalReport(choice.rows).data(choice.format)
            document = HistoryReportDocument(content: bytes, format: choice.format.fileFormat)
            documentName = choice.format.filename
            exportLease = lease
            exporting = true
        } catch { exportError = true }
    }

    private func sessionLabel(_ row: VocalSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(row.title).font(.headline)
            Text(row.date, format: .dateTime.year().month().day().hour().minute().second())
                .font(.subheadline).foregroundStyle(Color.pitchMuted)
            Text("Successful \(row.successful) · Measurable \(row.measurable) · Total \(row.trials.count)")
            if let rate = row.successRate {
                Text("Success rate: \(rate, format: .percent.precision(.fractionLength(1)))")
            } else {
                Text("No measurable trials")
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func reportOptions(_ rows: [VocalSummary]) -> some View {
        Section {
            Picker("Report format", selection: $format) {
                Text("JSON").tag(VocalReport.Format.json)
                Text("Session CSV").tag(VocalReport.Format.sessions)
                Text("Trial CSV").tag(VocalReport.Format.trials)
                Text("Markdown").tag(VocalReport.Format.markdown)
            }
            .accessibilityIdentifier("vocal-format")
            .pitchRow()
            Button {
                preview = Preview(revision: history.revision, rows: rows, format: format)
            } label: {
                Label("Review export (\(rows.count))", systemImage: "square.and.arrow.up")
            }
            .accessibilityIdentifier("vocal-preview")
            .pitchRow()
        } footer: {
            Text("Completed vocal summaries only. Rates exclude unmeasurable trials. Reports omit volume and capture settings. Results are shown per session.")
                .foregroundStyle(Color.pitchMuted)
        }
    }

    private var filters: some View {
        Section {
            Button {
                expanded.toggle()
            } label: {
                Label(selection == VocalSelection() ? "History filters" : "History filters active",
                      systemImage: "line.3.horizontal.decrease.circle")
            }
            .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("vocal-filters")
            .pitchRow()
            if expanded {
                Picker("Exercise", selection: $selection.module) {
                    Text("All exercises").tag(nil as VocalSelection.Module?)
                    Text("Pitch Control").tag(VocalSelection.Module.control as VocalSelection.Module?)
                    Text("Vocal Pitch Matching").tag(VocalSelection.Module.matching as VocalSelection.Module?)
                }
                .onChange(of: selection.module) {
                    selection.feedback = nil
                    selection.motion = nil
                    selection.tolerance = nil
                    selection.hold = nil
                }
                .accessibilityIdentifier("vocal-module")
                .pitchRow()
                Picker("Mode", selection: $selection.mode) {
                    Text("All modes").tag(nil as VocalSelection.Mode?)
                    Text("Practice").tag(VocalSelection.Mode.practice as VocalSelection.Mode?)
                    Text("Assessment").tag(VocalSelection.Mode.assessment as VocalSelection.Mode?)
                }
                .accessibilityIdentifier("vocal-mode")
                .pitchRow()
                Picker("Measurable trials", selection: $selection.measurability) {
                    Text("Any result").tag(nil as VocalSelection.Measurability?)
                    Text("All measurable").tag(Optional(VocalSelection.Measurability.all))
                    Text("Partly measurable").tag(Optional(VocalSelection.Measurability.partial))
                    Text("None measurable").tag(Optional(VocalSelection.Measurability.unmeasurable))
                }
                .accessibilityIdentifier("vocal-measurability")
                .pitchRow()
                if selection.module == .control {
                    Picker("Motion", selection: $selection.motion) {
                        Text("All motions").tag(nil as VocalControl.Motion?)
                        ForEach(VocalControl.Motion.allCases, id: \.self) { value in
                            Text(value.title).tag(Optional(value))
                        }
                    }
                    .pitchRow()
                } else {
                    Picker("Feedback", selection: $selection.feedback) {
                        Text("All feedback").tag(nil as VocalRound.Feedback?)
                        ForEach([VocalRound.Feedback.guided, .delayed, .unassisted], id: \.self) { value in
                            Text(value.title).tag(Optional(value))
                        }
                    }
                    .pitchRow()
                }
                if selection.module == .matching {
                    Picker("Tolerance (cents)", selection: $selection.tolerance) {
                        Text("Any tolerance").tag(nil as VocalMatching.Tolerance?)
                        ForEach(VocalMatching.Tolerance.allCases, id: \.self) { value in
                            Text(verbatim: "±\(value.rawValue)").tag(Optional(value))
                        }
                    }
                    .pitchRow()
                    Picker("Stable hold", selection: $selection.hold) {
                        Text("Any duration").tag(nil as VocalMatching.Hold?)
                        ForEach(VocalMatching.Hold.allCases, id: \.self) { value in
                            Text("\(Double(value.rawValue) / 1000, format: .number) s").tag(Optional(value))
                        }
                    }
                    .pitchRow()
                }
                date("From date", $selection.from)
                date("To date", $selection.through)
                if selection != VocalSelection() {
                    Button("Clear filters") { selection = VocalSelection() }
                        .accessibilityIdentifier("vocal-reset")
                        .pitchRow()
                }
            }
        } footer: {
            if expanded { Text("Dates use the local day of completion.") }
        }
    }

    @ViewBuilder private func date(_ title: LocalizedStringKey, _ value: Binding<Date?>) -> some View {
        if value.wrappedValue == nil {
            Button(title) { value.wrappedValue = .now }.pitchRow()
        } else {
            DatePicker(title, selection: Binding(
                get: { value.wrappedValue ?? .now }, set: { value.wrappedValue = $0 }
            ), displayedComponents: .date)
            .pitchRow()
            Button("Remove date filter") { value.wrappedValue = nil }
                .accessibilityLabel(Text("Remove date filter") + Text(": ") + Text(title))
                .pitchRow()
        }
    }
}

private extension VocalReport.Format {
    var fileFormat: HistoryReportFormat {
        switch self {
        case .json: .json
        case .sessions, .trials: .csv
        case .markdown: .markdown
        }
    }
    var filename: String {
        switch self {
        case .sessions: "pitchlab-vocal-sessions.csv"
        case .trials: "pitchlab-vocal-trials.csv"
        case .markdown: "pitchlab-vocal-report.md"
        case .json: "pitchlab-vocal-report.json"
        }
    }
}
