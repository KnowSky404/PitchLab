import PitchLabCore
import SwiftUI

struct HistoryFilters: View {
    @Binding var selection: HistorySelection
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
                Picker("Mode", selection: $selection.mode) {
                    Text("All modes").tag(nil as DirectionMode?)
                    Text("Practice").tag(DirectionMode.practice as DirectionMode?)
                    Text("Assessment").tag(DirectionMode.assessment as DirectionMode?)
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-mode-filter")
                .pitchRow()
                Picker("Pitch difference", selection: $selection.level) {
                    Text("All intervals").tag(nil as Int?)
                    ForEach(DirectionRound.levels, id: \.self) { level in
                        Text("\(level) cents").tag(level as Int?)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("history-interval-filter")
                .pitchRow()
                date("From date", $selection.from)
                date("To date", $selection.through)
                if selection.isActive {
                    Button("Clear filters") { selection = HistorySelection() }
                        .accessibilityIdentifier("history-filter-reset")
                        .pitchRow()
                }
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
