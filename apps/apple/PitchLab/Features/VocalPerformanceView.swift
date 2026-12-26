import PitchLabCore
import SwiftUI

struct VocalPerformanceEntry: View {
    @Environment(VocalHistory.self) private var history
    @Environment(\.scenePhase) private var scene
    @Binding var selection: VocalSelection
    let calendar: Calendar

    private struct Review: Identifiable {
        let id = UUID()
        let revision: UUID
        let result: VocalPerformance
    }

    @State private var review: Review?
    @State private var failed = false
    @State private var generation = UUID()

    var body: some View {
        let revision = history.revision
        let filters = selection
        let token = generation
        Button {
            guard scene == .active, token == generation, selection == filters, review == nil else { return }
            do {
                let data = try history.performance(selection: filters, calendar: calendar, revision: revision)
                review = Review(revision: revision, result: data)
                failed = false
            } catch { failed = true }
        } label: {
            Label {
                Text("Compare filtered sessions", tableName: "VocalConditions")
            } icon: { Image(systemName: "chart.bar.xaxis") }
        }
        .accessibilityIdentifier("vocal-performance")
        .pitchRow()
        .sheet(item: $review) { item in
            if scene == .active && history.revision == item.revision && !history.failed && review?.id == item.id {
                VocalPerformanceView(data: item.result)
            }
        }
        .onChange(of: selection) { close() }
        .onChange(of: calendar) { close() }
        .onChange(of: scene) { if scene != .active { close() } }
        .onChange(of: history.revision) { close() }
        .onDisappear { close() }
        if failed {
            Text("Couldn’t verify all saved fields. No comparison is available.", tableName: "VocalConditions")
                .foregroundStyle(Color.pitchNegative).pitchRow()
        }
    }

    private func close() {
        generation = UUID()
        review = nil
        failed = false
    }
}

private struct VocalPerformanceView: View {
    let data: VocalPerformance
    @Environment(\.dismiss) private var dismiss
    @State private var trends = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if typeSize.isAccessibilitySize {
                        mode.pickerStyle(.menu).pitchRow()
                    } else {
                        mode.pickerStyle(.segmented).pitchRow()
                    }
                    if trends {
                        Text("Up to five recent sessions per group, oldest first. Settings, feedback, replay and conditions must match.", tableName: "VocalConditions")
                            .pitchRow()
                    } else {
                        Text("Goals reached / measurable responses at the same target, settings and conditions. Excludes replays and delayed feedback.", tableName: "VocalConditions")
                            .pitchRow()
                    }
                }
                if trends { series } else { comparisons }
                Section {
                    Text("Filtered sessions: \(data.selected)", tableName: "VocalConditions").pitchRow()
                    if data.missingSetup > 0 {
                        Text("No saved setup: \(data.missingSetup)", tableName: "VocalConditions").pitchRow()
                    }
                    if data.missingConditions > 0 {
                        Text("Incomplete environment: \(data.missingConditions)", tableName: "VocalConditions").pitchRow()
                    }
                    if data.mixedRates > 0 {
                        Text("Input rate changed: \(data.mixedRates)", tableName: "VocalConditions").pitchRow()
                    }
                } footer: {
                    Text("Only saved device summaries with setup, full environment descriptions and a consistent input rate qualify. Matching records cannot establish acoustic equivalence or improvement.", tableName: "VocalConditions")
                }
            }
            .pitchListPage()
            .navigationTitle(Text("Vocal performance", tableName: "VocalConditions"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("performance-close")
                }
            }
        }
        .privacySensitive()
    }

    private var mode: some View {
        Picker(selection: $trends) {
            Text("Feedback pairs", tableName: "VocalConditions").tag(false)
            Text("Trends", tableName: "VocalConditions").tag(true)
        } label: { Text("Vocal performance", tableName: "VocalConditions") }
        .accessibilityIdentifier("performance-mode")
    }

    @ViewBuilder private var comparisons: some View {
        if let gap = data.gap {
            reason(gap).accessibilityIdentifier("performance-gap").pitchRow()
        }
        ForEach(data.pairs.indices, id: \.self) { index in
            let pair = data.pairs[index]
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(pair.latest, format: .dateTime.year().month().day().hour().minute().second())
                        .font(.subheadline).foregroundStyle(Color.pitchMuted)
                    settings(pair.tolerance, pair.holdMs)
                    LabeledContent("Guided", value: "\(pair.guided.successes) / \(pair.guided.measurable)")
                    LabeledContent("Unassisted assessment", value: "\(pair.unassisted.successes) / \(pair.unassisted.measurable)")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("performance-pair-\(index)")
                .pitchRow()
            } header: {
                Text("Matched group \(index + 1)", tableName: "VocalConditions")
            }
        }
    }

    private func reason(_ gap: VocalPerformance.Gap) -> Text {
        switch gap {
        case .empty: Text("No records match these filters.")
        case .missingEvidence: Text("No sessions have enough matching evidence. Check the exclusions below.", tableName: "VocalConditions")
        case .noMatching: Text("Feedback pairs require Vocal Pitch Matching. Check Trends for other exercises.", tableName: "VocalConditions")
        case .onePolicy: Text("Include both guided practice and unassisted assessment. Check the filters and saved settings.", tableName: "VocalConditions")
        case .noEligibleTrials: Text("Both feedback modes need measurable responses without replay.", tableName: "VocalConditions")
        case .differentConditions: Text("No shared target with the same settings, input rate and environment.", tableName: "VocalConditions")
        }
    }

    @ViewBuilder private var series: some View {
        if data.trends.isEmpty {
            reason(.missingEvidence).pitchRow()
        } else {
            Text("Voiced time includes every response. Success and means use scored responses with available values. A dash means no data.", tableName: "VocalConditions")
                .font(.footnote).foregroundStyle(Color.pitchMuted).pitchRow()
        }
        ForEach(data.trends.indices, id: \.self) { index in
            let trend = data.trends[index]
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    switch trend.mode {
                    case .control: Text(trend.motion?.title ?? "Pitch Control")
                    case .guided: Text("Matching · Guided", tableName: "Attempts")
                    case .delayed: Text("Matching · Delayed feedback", tableName: "Attempts")
                    case .unassisted: Text("Matching · Unassisted assessment", tableName: "Attempts")
                    }
                    if let tolerance = trend.tolerance, let hold = trend.holdMs { settings(tolerance, hold) }
                    if trend.replayed { Text("Reference replayed") }
                    if trend.sessions == 1 {
                        Text("One observation only", tableName: "VocalConditions").foregroundStyle(Color.pitchMuted)
                    }
                }.accessibilityElement(children: .combine)
                    .accessibilityIdentifier("performance-series-\(index)").pitchRow()
                ForEach(trend.points.indices, id: \.self) { position in
                    VStack(alignment: .leading, spacing: 8) {
                        VocalPointView(point: trend.points[position], control: trend.mode == .control)
                    }.pitchRow()
                }
            } header: {
                Text("Group \(index + 1) · n=\(trend.sessions)", tableName: "VocalConditions")
            }
        }
    }

    private func settings(_ tolerance: Int, _ hold: Int) -> Text {
        Text("±\(tolerance) cents · \(hold) ms", tableName: "VocalConditions")
    }
}
