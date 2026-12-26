import PitchLabCore
import SwiftUI

extension VocalSummary {
    var title: LocalizedStringKey {
        switch mode {
        case .control: motion.flatMap(VocalControl.Motion.init(rawValue:))?.title ?? "Pitch Control"
        case .guided: "Guided"
        case .delayed: "Delayed feedback"
        case .unassisted: "Unassisted assessment"
        }
    }
}

struct VocalSummaryView: View {
    let summary: VocalSummary
    @Environment(\.locale) private var locale
    private let responses: [VocalRound.Result]?
    private let indicators: VocalIndicators?

    init(summary: VocalSummary, current: VocalPractice? = nil, showIndicators: Bool = false) {
        indicators = showIndicators ? summary.indicators : nil
        self.summary = summary
        if let current, current.id == summary.id, let completed = current.completed,
           completed.count == summary.trials.count {
            responses = completed
        } else {
            responses = nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(summary.title).font(.headline).accessibilityIdentifier("vocal-result")
            if let tolerance = summary.tolerance, let hold = summary.holdMs {
                Text("±\(tolerance) cents · \(Double(hold) / 1000, format: .number) s")
            }
            ForEach(summary.trials.indices, id: \.self) { index in
                let item = summary.trials[index]
                Divider()
                if summary.trials.count > 1 {
                    Text("Trial \(index + 1) of \(summary.trials.count)").font(.headline)
                }
                switch item.outcome {
                case .success:
                    Label("Goal reached", systemImage: "checkmark.circle")
                case .failure:
                    Label("Goal not reached", systemImage: "arrow.counterclockwise")
                case .unmeasurable:
                    Label("Not enough reliable pitch to score", systemImage: "waveform.slash")
                }
                LabeledContent("Voiced time", value: item.coverage, format: .percent.precision(.fractionLength(1)))
                if let target = item.targetHz {
                    LabeledContent("Target frequency") {
                        Text("\(target, format: .number.precision(.fractionLength(2))) Hz")
                    }
                    if item.replayed { Text("Reference replayed") }
                }
                if let hold = item.longestMs {
                    LabeledContent("Longest hold") {
                        Text("\(hold / 1000, format: .number.precision(.fractionLength(2))) s")
                    }
                }
                if let consistency = item.consistency {
                    LabeledContent("Consistency", value: consistency, format: .percent.precision(.fractionLength(1)))
                }
                cents("Pitch change", item.changeCents)
                cents("Change at turn", item.turnCents)
                cents("Pitch deviation (SD)", item.sdCents)
                cents("Mean absolute error", item.meanAbsoluteCents)
                if let final = item.finalCents {
                    LabeledContent("Final error") {
                        Text("\(VocalResponseDetails.signedCents(final, locale: locale)) cents")
                    }
                }
                if let indicators {
                    SavedIndicators(reading: indicators.readings[index], control: summary.mode == .control)
                }
                if let responses {
                    VocalResponseDetails(result: responses[index], number: index + 1)
                }
            }
        }
        .padding()
        .pitchPanel()
    }

    @ViewBuilder private func cents(_ label: LocalizedStringKey, _ value: Double?) -> some View {
        if let value {
            LabeledContent(label) {
                Text("\(value, format: .number.precision(.fractionLength(1))) cents")
            }
        }
    }
}

private struct SavedVocalSetup: View {
    let settings: VocalSetupEvidence

    private var source: LocalizedStringKey {
        switch settings.source {
        case .anchor: "Saved anchor"
        case .list: "Pitch list"
        case .fixed: "Single pitch"
        case .region: "Random range"
        case .control: "Pitch Control"
        }
    }

    private func frequencies(_ values: [Double]) -> Text {
        Text(verbatim: values.map { $0.formatted(.number.precision(.fractionLength(0...2))) + " Hz" }
            .joined(separator: " · "))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Saved setup", tableName: "VocalFeedback").font(.headline)
                .accessibilityIdentifier("vocal-setup-saved")
            LabeledContent("Training volume", value: settings.appVolume, format: .percent)
            Text("Input sample rate by trial", tableName: "VocalFeedback")
            frequencies(settings.inputRates)
                .accessibilityIdentifier("vocal-setup-rates")
            if settings.source != .control {
                LabeledContent("Target source") { Text(source) }
                if let low = settings.lowHz, let high = settings.highHz {
                    Text("Target bounds", tableName: "VocalFeedback")
                    frequencies([low, high])
                }
                if settings.source == .list { frequencies(settings.targets) }
            }
        }
        .privacySensitive()
    }
}

private struct SavedVocalTraces: View {
    let summary: VocalSummary
    let traces: VocalTraceEvidence

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Saved pitch traces", tableName: "VocalFeedback")
                .font(.headline).accessibilityIdentifier("vocal-local-traces")
            ForEach(traces.windows.indices, id: \.self) { index in
                let points = traces.windows[index].map(\.observation)
                Text("Trial \(index + 1) of \(summary.trials.count)")
                if points.contains(where: { $0.frequencyHz != nil }) {
                    MonitorTrace(points: points, target: summary.trials[index].targetHz,
                                 tolerance: summary.tolerance ?? 0)
                } else {
                    Text("No reliable pitch in this trace.", tableName: "WebRestore")
                }
            }
        }
        .privacySensitive()
    }
}

struct VocalHistorySection: View {
    @Environment(VocalHistory.self) private var store

    let filtered: [VocalSummary]?

    var body: some View {
        if store.failed {
            Text("Vocal summaries are unavailable. No records were replaced.")
                .foregroundStyle(Color.pitchNegative)
        }
        let visible = store.failed ? [] : (filtered ?? store.visibleSummaries)
        if !visible.isEmpty {
            Section("Vocal summaries on this device") {
                ForEach(visible) { item in
                    DisclosureGroup {
                        VocalSummaryView(summary: item, showIndicators: filtered == nil)
                        if filtered == nil {
                            if let evidence = item.setupEvidence {
                                SavedVocalSetup(settings: evidence)
                            }
                            SavedVocalConditions(summary: item)
                            if let traces = item.traceEvidence {
                                SavedVocalTraces(summary: item, traces: traces)
                            }
                            DeleteVocalSummaryButton(summary: item)
                        }
                    } label: {
                        VStack(alignment: .leading) {
                            Text(item.mode == .control ? "Pitch Control" : "Vocal Pitch Matching")
                            Text(item.title).font(.subheadline)
                            Text(item.date, format: .dateTime.year().month().day().hour().minute())
                                .font(.caption).foregroundStyle(Color.pitchMuted)
                        }
                    }
                    .accessibilityIdentifier("vocal-history")
                }
            }
            .pitchRow()
        }
    }
}

struct DeleteVocalSummaryButton: View {
    let summary: VocalSummary
    @Environment(VocalHistory.self) private var store
    @State private var pending: Review?
    @State private var rejected = false

    private struct Review {
        let item: VocalSummary
        let revision: UUID
    }

    var body: some View {
        Button("Delete summary", role: .destructive) {
            rejected = false
            pending = Review(item: summary, revision: store.revision)
        }
        .buttonStyle(.borderless)
        .disabled(store.failed)
        .accessibilityIdentifier("vocal-delete")
        .alert("Delete this vocal summary?", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { review in
            Button("Delete summary", role: .destructive) {
                rejected = !store.delete(review.item, reviewedAt: review.revision)
            }
            Button("Cancel", role: .cancel) {}
        } message: { review in
            if review.item.retainedIndicators != nil {
                Text("This also deletes the saved indicators.", tableName: "VocalFeedback")
            }
            if review.item.localConditions != nil {
                Text("This also deletes the saved conditions and notes.", tableName: "VocalConditions")
            }
            if review.item.traceEvidence != nil {
                Text("This also removes the saved pitch traces.", tableName: "VocalFeedback")
            }
            let date = Text(review.item.date, format: .dateTime.year().month().day().hour().minute().second())
            Text("\(Text(review.item.title)) · \(date)\n\nOnly this saved summary will be deleted from this device. Exported files are unchanged. This cannot be undone.")
        }
        if rejected && !store.failed {
            Text("Nothing deleted. Finish any export and review the saved session again.")
                .foregroundStyle(Color.pitchNegative)
                .accessibilityIdentifier("vocal-delete-rejected")
        }
    }
}
