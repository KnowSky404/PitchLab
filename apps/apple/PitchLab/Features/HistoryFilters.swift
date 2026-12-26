import PitchLabCore
import SwiftUI

struct HistoryFilters: View {
    @Binding var selection: HistorySelection
    let protocols: Set<HistoryProtocol>
    @State private var expanded = false

    var body: some View {
        Section {
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Label(selection.isActive ? "History filters active" : "History filters",
                          systemImage: "line.3.horizontal.decrease.circle")
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(expanded ? Text("Expanded") : Text("Collapsed"))
            .accessibilityIdentifier("history-filters")
            .pitchRow()
            if selection.isActive {
                Button("Clear filters") { selection = HistorySelection() }
                    .accessibilityIdentifier("history-filter-reset")
                    .pitchRow()
            }
            if expanded {
                Picker("Record source", selection: $selection.source) {
                    Text("All sources").tag(nil as HistorySelection.Source?)
                    Text("Apple app history").tag(HistorySelection.Source.native as HistorySelection.Source?)
                    Text("Imported Web trials").tag(HistorySelection.Source.webExchange as HistorySelection.Source?)
                    Text("Imported Apple summaries").tag(HistorySelection.Source.appleExchange as HistorySelection.Source?)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-source-filter")
                .pitchRow()
                if protocols.contains(.direction) || selection.webProtocol != nil {
                    HistoryProtocolPicker(selection: $selection.webProtocol, available: protocols)
                        .accessibilityIdentifier("history-protocol-filter")
                        .pitchRow()
                }
                Picker("Mode", selection: $selection.mode) {
                    Text("All modes").tag(nil as DirectionMode?)
                    Text("Practice").tag(DirectionMode.practice as DirectionMode?)
                    Text("Assessment").tag(DirectionMode.assessment as DirectionMode?)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-mode-filter")
                .pitchRow()
                Picker(selection: $selection.status) {
                    Text("All statuses", tableName: "NativeFilters").tag(nil as HistorySelection.Status?)
                    Text("Completed", tableName: "NativeFilters").tag(Optional(HistorySelection.Status.completed))
                    Text("Incomplete round", tableName: "Attempts").tag(Optional(HistorySelection.Status.incomplete))
                    Text("Abandoned round", tableName: "RoundStatus").tag(Optional(HistorySelection.Status.abandoned))
                    Text("Invalid round", tableName: "RoundStatus").tag(Optional(HistorySelection.Status.invalid))
                } label: { Text("Status", tableName: "NativeFilters") }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-status-filter")
                .pitchRow()
                Picker("Exercise", selection: $selection.exercise) {
                    Text("All exercises").tag(nil as HistorySelection.Exercise?)
                    Text("Pitch Direction").tag(Optional(HistorySelection.Exercise.direction))
                    Text("Pitch Control").tag(Optional(HistorySelection.Exercise.control))
                    Text("Vocal Pitch Matching").tag(Optional(HistorySelection.Exercise.matching))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-exercise-filter")
                .pitchRow()
                Picker("Feedback", selection: $selection.feedback) {
                    Text("All feedback").tag(nil as HistorySelection.Feedback?)
                    Text("Immediate", tableName: "WebRestore").tag(Optional(HistorySelection.Feedback.immediate))
                    Text("Final", tableName: "WebRestore").tag(Optional(HistorySelection.Feedback.final))
                    Text("Guided").tag(Optional(HistorySelection.Feedback.guided))
                    Text("Delayed feedback").tag(Optional(HistorySelection.Feedback.delayed))
                    Text("Unassisted assessment").tag(Optional(HistorySelection.Feedback.unassisted))
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-feedback-filter")
                .pitchRow()
                Picker(selection: $selection.difficulty) {
                    Text("Any level or motion", tableName: "WebRestore").tag(nil as HistorySelection.Difficulty?)
                    ForEach(VocalControl.Motion.allCases, id: \.self) { value in
                        Text(value.title).tag(Optional(HistorySelection.Difficulty.motion(value)))
                    }
                    ForEach(DirectionRound.levels, id: \.self) { level in
                        Text("\(level) cents").tag(Optional(HistorySelection.Difficulty.cents(level)))
                    }
                } label: { Text("Level or motion", tableName: "WebRestore") }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-interval-filter")
                .pitchRow()
                date("From date", $selection.from)
                date("To date", $selection.through)
                Text("Dates use local completion time or checkpoint start time. Cents match intervals or tolerance. Vocal checkpoints have no motion or tolerance.", tableName: "NativeFilters")
                    .font(.footnote).foregroundStyle(Color.pitchMuted)
                    .pitchRow()
            }
        }
    }

    @ViewBuilder
    private func date(_ title: LocalizedStringKey, _ value: Binding<Date?>) -> some View {
        if value.wrappedValue != nil {
            DatePicker(title, selection: Binding(
                get: { value.wrappedValue ?? .now },
                set: { if value.wrappedValue != nil { value.wrappedValue = $0 } }
            ), displayedComponents: .date)
            .pitchRow()
            Button("Remove date filter") { value.wrappedValue = nil }
                .accessibilityLabel(Text("Remove date filter") + Text(": ") + Text(title))
                .pitchRow()
        } else {
            Button(title) { value.wrappedValue = .now }.pitchRow()
        }
    }
}

struct HistoryProtocolPicker: View {
    @Binding var selection: HistoryProtocol?
    let available: Set<HistoryProtocol>

    var body: some View {
        Picker(selection: $selection) {
            Text("All protocols", tableName: "NativeFilters").tag(nil as HistoryProtocol?)
            // Keep a removed protocol selectable until cleared. Never silently broaden a filter.
            ForEach(HistoryProtocol.allCases.filter { available.contains($0) || selection == $0 }, id: \.self) { value in
                if value == .noWebID {
                    Text("No Web protocol ID", tableName: "NativeFilters").tag(Optional(value))
                } else {
                    Text(verbatim: value.rawValue + " v1").tag(Optional(value))
                }
            }
        } label: {
            Text("Web protocol", tableName: "NativeFilters")
        }
        .pickerStyle(.menu)
    }
}
