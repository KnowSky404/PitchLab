import SwiftUI

private func evidenceText(_ key: LocalizedStringKey) -> Text { Text(key, tableName: "Evidence") }

struct FixedEvidenceView: View {
    let filter: HistoryStore.EvidenceFilter
    let calendar: Calendar
    @Environment(HistoryStore.self) private var history
    @Environment(\.scenePhase) private var phase
    @State private var reading: Reading?

    private struct Request: Equatable {
        let stamp: HistoryStore.EvidenceStamp
        let filter: HistoryStore.EvidenceFilter
        let calendar: Calendar
    }

    private struct Reading {
        let request: Request
        let report: FixedEvidence?
    }

    private var request: Request? {
        guard phase == .active, let stamp = history.evidenceStamp else { return nil }
        return Request(stamp: stamp, filter: filter, calendar: calendar)
    }

    var body: some View {
        let current = request
        Section {
            if let current {
                let expanded = reading?.request == current
                Button {
                    guard current == request else { return }
                    if expanded {
                        reading = nil
                    } else {
                        let value = try? history.fixedEvidence(filter, calendar: calendar, stamp: current.stamp)
                        reading = current == request ? Reading(request: current, report: value) : nil
                    }
                } label: {
                    Label {
                        evidenceText("Pitch Direction · Fixed-level assessments")
                    } icon: { Image(systemName: expanded ? "chevron.up" : "chart.bar") }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("fixed-evidence")
                .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
                if expanded {
                    if let report = reading?.report {
                        content(report)
                    } else {
                        evidenceText("Could not verify the selected records. Reopen History and check their source.")
                            .foregroundStyle(Color.pitchNegative)
                    }
                }
            } else if phase == .active {
                evidenceText("Fixed-level evidence needs verified local history with sync off.")
                    .foregroundStyle(Color.pitchMuted)
            }
        }
        .pitchRow()
        .onChange(of: current) { reading = nil }
        .onDisappear { reading = nil }
    }

    @ViewBuilder private func content(_ report: FixedEvidence) -> some View {
        let groups = report.groups
        if groups.isEmpty {
            evidenceText("No verified complete assessments match these conditions.")
                .accessibilityIdentifier("fixed-empty")
        }
        if case .device = filter {
            evidenceText("Only original device assessments with verified retained answers qualify. Imported, shared and simulated results are excluded.")
            if report.excluded > 0 {
                let label = evidenceText("Selected summaries without eligible evidence")
                Text("\(label) · \(report.excluded)")
            }
            evidenceText("Unfinished checkpoints lack exact playback conditions and cannot be grouped.")
        } else {
            evidenceText("Only completed restored Web trials are available. Unfinished sessions are not restored. Each archive is shown separately.")
        }
        if !groups.isEmpty {
            evidenceText("All eligible completed rounds in the current filters. Uniform guessing gives 50%.")
            ForEach(groups) { group in
                FixedEvidenceRow(group: group)
            }
            evidenceText("Descriptive limits assume independent answers and constant accuracy. Balanced questions, repetition, selection, early exits and device differences can affect the estimate. No acoustic equivalence, progress or hearing threshold can be inferred.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
                .accessibilityIdentifier("fixed-limits")
        }
    }
}

private struct FixedEvidenceRow: View {
    let group: FixedEvidence.Group

    private var source: Text {
        switch group.id.source {
        case .device: evidenceText("This device · Apple assessment v1")
        case .webDirection: evidenceText("Web v1 · Restored Direction archive")
        case .webSessions: evidenceText("Web v1 · Restored mixed archive")
        }
    }

    private func percent(_ value: Double) -> String {
        FixedEvidence.percentage(value)
    }

    var body: some View {
        let key = group.id
        let estimate = group.estimate
        let level = Text("\(key.level) cents")
        let volume = evidenceText("Volume")
        let gain = evidenceText("Fixed gain")
        let complete = evidenceText("Completed assessments")
        let accuracy = evidenceText("Accuracy")
        let limits = evidenceText("95% Wilson interval")
        VStack(alignment: .leading, spacing: 7) {
            source.font(.headline)
            Text("\(level) · \(WebDirection.number(key.minHz))–\(WebDirection.number(key.maxHz)) Hz")
            Text("\(volume) \(WebDirection.number(key.volumePercent))% · \(gain) \(String(format: "%.4f", key.gain))")
            Text("\(complete) · \(group.sessions)")
            Text("\(accuracy) · \(percent(estimate.accuracy)) · \(group.correct) / \(group.answered)")
                .font(.title3.bold().monospacedDigit())
            Text("\(limits) · \(percent(estimate.low))–\(percent(estimate.high))")
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fixed-group")
    }
}
