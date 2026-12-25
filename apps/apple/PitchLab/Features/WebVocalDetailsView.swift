import PitchLabCore
import SwiftUI

struct WebVocalDetailsView: View {
    let details: RestoredVocalDetails
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                if let tolerance = details.tolerance, let hold = details.holdMs {
                    Text("±\(tolerance) cents · \(Double(hold) / 1000, format: .number) s")
                        .pitchRow()
                }
                ForEach(details.trials.indices, id: \.self) { index in
                    Section {
                        response(details.trials[index])
                    } header: {
                        Text("Trial \(index + 1) of \(details.trials.count)")
                    }
                    .pitchRow()
                }
                NavigationLink {
                    RestoredSeriesView(details: details)
                } label: {
                    Text("Same settings", tableName: "WebRestore")
                }
                .accessibilityIdentifier("restored-series")
                .pitchRow()
            }
            .privacySensitive()
            .pitchListPage()
            .navigationTitle(Text("Response details", tableName: "VocalFeedback"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("web-vocal-done")
                }
            }
        }
    }

    @ViewBuilder
    private func response(_ trial: WebVocalInspection.Response) -> some View {
        switch trial.outcome {
        case .success: Label("Goal reached", systemImage: "checkmark.circle")
        case .failure: Label("Goal not reached", systemImage: "arrow.counterclockwise")
        case .unmeasurable: Label("Not enough reliable pitch to score", systemImage: "waveform.slash")
        }
        LabeledContent("Voiced time", value: trial.coverage, format: .percent.precision(.fractionLength(1)))
        LabeledContent { Text(trial.frames, format: .number) } label: {
            Text("Reliable frames", tableName: "VocalFeedback")
        }
        if let target = trial.targetHz {
            LabeledContent("Target frequency") {
                Text("\(target, format: .number.precision(.fractionLength(2))) Hz")
            }
            if trial.replayed { Text("Reference replayed") }
        } else if let start = trial.startHz {
            LabeledContent { Text("\(start, format: .number.precision(.fractionLength(2))) Hz") } label: {
                Text("Starting pitch", tableName: "VocalFeedback")
            }
        }
        if let points = trial.trace {
            if points.contains(where: { $0.frequencyHz != nil }) {
                MonitorTrace(points: points, target: trial.targetHz ?? trial.startHz, tolerance: details.tolerance ?? 0)
                Text("Five seconds of pitch relative to the reference. Gaps indicate missing readings.", tableName: "WebRestore")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
            } else {
                Text("No reliable pitch in this trace.", tableName: "WebRestore")
            }
        } else {
            Text("No pitch trace was saved for this trial.", tableName: "WebRestore")
        }
    }
}

private struct RestoredSeriesView: View {
    let details: RestoredVocalDetails
    @Environment(HistoryStore.self) private var history
    @Environment(VocalHistory.self) private var vocals
    @Environment(\.scenePhase) private var phase
    @State private var series: WebVocalInspection.Series?
    @State private var failed = false

    var body: some View {
        Form {
            if phase == .active && details.isCurrent(in: history) {
                if let series {
                    Section {
                        Text("Web sessions with these settings · \(series.count)", tableName: "WebRestore")
                            .font(.headline).accessibilityIdentifier("restored-series-count")
                        Text("Up to five recent sessions, oldest first. Older selections may fall outside this list. Protocol, volume, input settings, notes and replay counts match. The room and hardware may differ.", tableName: "WebRestore")
                        Text("Coverage includes every trial. Other values use measurable trials with that result. A dash means no value.", tableName: "WebRestore")
                    }.pitchRow()
                    Section {
                        DisclosureGroup {
                            report(series.report, control: series.control)
                        } label: {
                            Text("All trials with these settings", tableName: "WebRestore")
                        }
                        .accessibilityIdentifier("restored-trial-report")
                    }.pitchRow()
                    ForEach(series.recent.indices, id: \.self) { index in
                        point(series.recent[index], control: series.control)
                    }
                    if !series.comparisons.isEmpty, let tolerance = details.tolerance, let hold = details.holdMs {
                        Section {
                            Text("±\(tolerance) cents · \(Double(hold) / 1000, format: .number) s")
                            Text("Counts across all restored Web sessions for the selected targets under matching conditions. Only measurable trials without replay count. Feedback groups are shown separately.", tableName: "WebRestore")
                            ForEach(series.comparisons, id: \.hz) { pair in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(pair.hz, format: .number.precision(.fractionLength(2))) Hz")
                                        .font(.headline)
                                    Text("Guided · \(pair.guided.successes) of \(pair.guided.measurable)", tableName: "WebRestore")
                                        .accessibilityIdentifier("web-guided-count")
                                    Text("Unassisted · \(pair.unassisted.successes) of \(pair.unassisted.measurable)", tableName: "WebRestore")
                                        .accessibilityIdentifier("web-unassisted-count")
                                }
                            }
                        } header: {
                            Text("Successes by feedback", tableName: "WebRestore")
                        }
                        .pitchRow()
                    }
                } else if failed {
                    Text("Couldn’t verify the local sessions. Reopen History.", tableName: "WebRestore").pitchRow()
                } else {
                    ProgressView().pitchRow()
                }
            }
        }
        .privacySensitive()
        .pitchListPage()
        .navigationTitle(Text("Same settings", tableName: "WebRestore"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { series = nil }
    }

    private func verifiedRows() throws -> [WebSession] {
        try Task.checkCancellation()
        guard phase == .active, details.isCurrent(in: history), let token = history.webRestoreToken
        else { throw ManualError.conflict }
        let rows = history.restoredSessions.filter(\.isVocal)
        _ = try history.checkRestore(rows, token: token, vocals: vocals)
        return rows
    }

    private func load() async {
        do {
            let rows = try verifiedRows()
            let result = try await WebVocalInspection.SeriesReader().read(rows, selected: details.id)
            guard try verifiedRows() == rows else { throw ManualError.conflict }
            series = result
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    @ViewBuilder
    private func report(_ value: WebVocalInspection.Series.Report, control: Bool) -> some View {
        Text("Successful / measurable / total · \(value.successes) / \(value.measurable) / \(value.trials)", tableName: "WebRestore")
            .accessibilityIdentifier("restored-trial-counts")
        Text("Minimum / upper median / maximum. Each count includes only trials with that value. Timing is uncalibrated.", tableName: "WebRestore")
            .foregroundStyle(Color.pitchMuted)
        distribution("Voiced time (%)", value.coverage)
        distribution("Pitch SD (cents)", value.stability)
        if control {
            Text("Direction or steady · \(value.direction) of \(value.measurable)", tableName: "WebRestore")
        } else {
            distribution("Initial absolute error (cents)", value.initialError)
            distribution("Mean absolute error (cents)", value.meanError)
            distribution("Time to hold (ms)", value.holdMs)
            Text("Successful corrections · \(value.corrections)", tableName: "WebRestore")
        }
    }

    private func distribution(_ title: LocalizedStringKey, _ value: WebVocalInspection.Series.Distribution?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title, tableName: "WebRestore").font(.subheadline)
            if let value {
                let numbers = [value.minimum, value.upperMedian, value.maximum].map {
                    $0.formatted(.number.precision(.fractionLength(1)))
                }
                Text(verbatim: numbers.joined(separator: " / "))
                    .monospacedDigit()
            } else {
                Text(verbatim: "—")
            }
            Text("Contributing trials · \(value?.count ?? 0)", tableName: "WebRestore")
                .foregroundStyle(Color.pitchMuted).font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }

    private func point(_ value: WebVocalInspection.Series.Point, control: Bool) -> some View {
        Section {
            Text("Measurable trials · \(value.measurable) of \(value.trials)", tableName: "WebRestore")
            metric("Voiced time (%)", value.coverage * 100)
            metric("Success (%)", value.success.map { $0 * 100 })
            metric("Pitch SD (cents)", value.stability)
            if control {
                metric("Direction or steady (%)", value.direction.map { $0 * 100 })
            } else {
                metric("Initial absolute error (cents)", value.initialError)
                metric("Mean absolute error (cents)", value.meanError)
                metric("Time to hold (ms)", value.holdMs)
            }
        } header: {
            Text(value.startedAt, format: .dateTime.year().month().day().hour().minute().second())
        }
        .pitchRow()
    }

    private func metric(_ label: LocalizedStringKey, _ value: Double?) -> some View {
        LabeledContent {
            if let value {
                Text(value, format: .number.precision(.fractionLength(1)))
            } else {
                Text(verbatim: "—")
            }
        } label: {
            Text(label, tableName: "WebRestore")
        }
    }
}
