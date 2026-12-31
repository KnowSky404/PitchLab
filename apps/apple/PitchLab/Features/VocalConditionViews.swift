import SwiftUI

private enum ConditionField: String, CaseIterable {
    case device, system, output, microphone, volume, noise, notes

    var key: WritableKeyPath<VocalConditions, String> {
        switch self {
        case .device: \.device
        case .system: \.system
        case .output: \.output
        case .microphone: \.microphone
        case .volume: \.volume
        case .noise: \.noise
        case .notes: \.notes
        }
    }

    var label: Text {
        switch self {
        case .device: Text("Device", tableName: "VocalConditions")
        case .system: Text("Operating system", tableName: "VocalConditions")
        case .output: Text("Audio output", tableName: "VocalConditions")
        case .microphone: Text("Microphone", tableName: "VocalConditions")
        case .volume: Text("Device volume", tableName: "VocalConditions")
        case .noise: Text("Background noise", tableName: "VocalConditions")
        case .notes: Text("Notes (optional)", tableName: "VocalConditions")
        }
    }
}

struct VocalConditionDraft: Equatable {
    let id = UUID()
    var values = VocalConditions()
}

struct VocalConditionEditor: View {
    @Binding var draft: VocalConditionDraft?
    @Environment(VocalHistory.self) private var history

    var body: some View {
        Toggle(isOn: Binding(get: { draft != nil }, set: { enabled in
            if enabled != (draft != nil) { draft = enabled ? VocalConditionDraft() : nil }
        })) {
            Text("Include training conditions", tableName: "VocalConditions")
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier("vocal-conditions-consent")
        if let current = draft {
            Text("Saved only with this local summary. Excluded from reports and sync. Avoid personal details. Use one line per field, up to 150 UTF-16 units.", tableName: "VocalConditions")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
            if current.values == VocalConditions(), history.visibleSummaries.first?.localConditions?.reusable != nil {
                Button {
                    guard draft == current, let previous = try? history.verifiedRows().first?.localConditions?.reusable else { return }
                    draft?.values = previous
                } label: {
                    Text("Reuse last setup without notes", tableName: "VocalConditions")
                }
                .accessibilityIdentifier("vocal-conditions-reuse")
            }
            ForEach(ConditionField.allCases, id: \.self) { field in
                VStack(alignment: .leading, spacing: 5) {
                    field.label.font(.subheadline)
                    TextField(text: Binding(
                        get: { draft?.values[keyPath: field.key] ?? "" },
                        set: { draft?.values[keyPath: field.key] = $0 }
                    )) { field.label }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("vocal-condition-" + field.rawValue)
                    .privacySensitive()
                }
            }
            Text("For comparison, include the round setup and all six environment fields. Notes must also match.", tableName: "VocalConditions")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
            if !current.values.valid {
                Text("Enter at least one value. Check length and remove line breaks or control characters.", tableName: "VocalConditions")
                    .font(.footnote).foregroundStyle(Color.pitchNegative)
            }
        }
    }
}

struct SavedVocalConditions: View {
    let summary: VocalSummary
    @Environment(VocalHistory.self) private var history
    @Environment(\.scenePhase) private var scene
    @State private var openedAt: UUID?

    var body: some View {
        if let conditions = summary.localConditions {
            let showing = scene == .active && openedAt == history.revision && !history.failed
            // A List can recycle the button while the user reads later points.
            // Tie disclosure lifetime to the full row, not that scrolling control.
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    guard scene == .active, let rows = try? history.verifiedRows(), rows.contains(summary) else { return }
                    openedAt = showing ? nil : history.revision
                } label: {
                    if showing {
                        Text("Hide conditions and comparison", tableName: "VocalConditions")
                    } else {
                        Text("View conditions and comparison", tableName: "VocalConditions")
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("vocal-conditions-review")
                if showing {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(ConditionField.allCases, id: \.self) { field in
                            let value = conditions[keyPath: field.key]
                            LabeledContent {
                                Text(verbatim: value.isEmpty ? "—" : value)
                            } label: { field.label }
                        }
                        if !conditions.complete || summary.setupEvidence == nil {
                            Text("Not enough saved setup or environment details to compare.", tableName: "VocalConditions")
                        } else {
                            comparison
                        }
                    }
                    .privacySensitive()
                }
            }
            .onDisappear { openedAt = nil }
            .onChange(of: scene) { if scene != .active { openedAt = nil } }
        }
    }

    @ViewBuilder private var comparison: some View {
        let points = VocalComparison.points(through: summary, in: history.visibleSummaries)
        if points.isEmpty {
            Text("No earlier local round with matching settings and descriptions.", tableName: "VocalConditions")
                .accessibilityIdentifier("vocal-comparison-empty")
        } else {
            Text("Matching local rounds", tableName: "VocalConditions")
                .font(.headline).accessibilityIdentifier("vocal-comparison")
            Text("Up to five rounds ending here. Matching descriptions do not verify acoustics or show improvement.", tableName: "VocalConditions")
            LabeledContent {
                Text(summary.title)
            } label: { Text("Same exercise and feedback", tableName: "VocalFeedback") }
            Text("Voiced time includes every response. Success and means use scored responses with available values. A dash means no data.", tableName: "VocalConditions")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
            ForEach(points.indices, id: \.self) { index in
                let point = points[index]
                Divider()
                if index == points.indices.last {
                    Text("Selected round", tableName: "VocalConditions").font(.headline)
                }
                VocalPointView(point: point, control: summary.mode == .control)
            }
        }
    }
}

struct VocalPointView: View {
    let point: VocalComparison.Point
    let control: Bool

    var body: some View {
        Text(point.date, format: .dateTime.year().month().day().hour().minute().second()).font(.subheadline.bold())
        LabeledContent("Voiced time") {
            Text(verbatim: "\(point.coverage.formatted(.percent.precision(.fractionLength(1)))) (n=\(point.responses))")
        }
        LabeledContent {
            if point.measurable > 0 {
                Text(verbatim: "\(point.successful)/\(point.measurable)")
            } else {
                Text(verbatim: "— (n=0)")
            }
        } label: { Text("Goal reached / scored", tableName: "VocalConditions") }
        mean(Text("Pitch deviation (SD)"), point.deviations)
        if control {
            LabeledContent {
                if point.directions.isEmpty {
                    Text(verbatim: "— (n=0)")
                } else {
                    Text(verbatim: "\(point.directions.count { $0 })/\(point.directions.count)")
                }
            } label: { Text("Direction or steady correct", tableName: "VocalFeedback") }
        } else {
            mean(Text("Initial absolute error", tableName: "VocalFeedback"), point.initialErrors)
            mean(Text("Mean absolute error"), point.errors)
            mean(Text("Time to hold", tableName: "VocalFeedback"), point.qualificationTimes, milliseconds: true)
        }
    }

    private func mean(_ label: Text, _ values: [Double], milliseconds: Bool = false) -> some View {
        LabeledContent {
            if values.isEmpty {
                Text(verbatim: "— (n=0)")
            } else {
                let mean = values.reduce(0, +) / Double(values.count)
                VStack(alignment: .trailing) {
                    if milliseconds {
                        Text("\(mean, format: .number.precision(.fractionLength(0))) ms", tableName: "VocalFeedback")
                    } else {
                        Text("\(mean, format: .number.precision(.fractionLength(1))) cents")
                    }
                    Text(verbatim: "n=\(values.count)").font(.caption)
                }
            }
        } label: { label }
    }
}
