import PitchLabCore
import SwiftUI

struct HistoryFilters: View {
    @Binding var selection: HistorySelection
    @State private var expanded = false

    var body: some View {
        Section {
            DisclosureGroup(isExpanded: $expanded) {
                Picker("Mode", selection: $selection.mode) {
                    Text("All modes").tag(nil as DirectionMode?)
                    Text("Practice").tag(DirectionMode.practice as DirectionMode?)
                    Text("Assessment").tag(DirectionMode.assessment as DirectionMode?)
                }
                .accessibilityIdentifier("history-mode-filter")
                Picker("Pitch difference", selection: $selection.level) {
                    Text("All intervals").tag(nil as Int?)
                    ForEach(DirectionRound.levels, id: \.self) { level in
                        Text("\(level) cents").tag(level as Int?)
                    }
                }
                .accessibilityIdentifier("history-interval-filter")
                date("From date", $selection.from)
                date("To date", $selection.through)
                if selection.isActive {
                    Button("Clear filters") { selection = HistorySelection() }
                        .accessibilityIdentifier("history-filter-reset")
                }
            } label: {
                Label(selection.isActive ? "History filters active" : "History filters", systemImage: "line.3.horizontal.decrease.circle")
            }
            .accessibilityIdentifier("history-filters")
            .pitchRow()
        }
    }

    @ViewBuilder
    private func date(_ title: LocalizedStringKey, _ value: Binding<Date?>) -> some View {
        if value.wrappedValue != nil {
            DatePicker(title, selection: Binding(
                get: { value.wrappedValue ?? .now },
                set: { if value.wrappedValue != nil { value.wrappedValue = $0 } }
            ), displayedComponents: .date)
            Button("Remove date filter") { value.wrappedValue = nil }
                .accessibilityLabel(Text("Remove date filter") + Text(": ") + Text(title))
        } else {
            Button(title) { value.wrappedValue = .now }
        }
    }
}
