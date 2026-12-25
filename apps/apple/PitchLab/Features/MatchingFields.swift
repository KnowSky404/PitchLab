import PitchLabCore
import SwiftUI

struct MatchingSetup {
    enum Source { case fixed, anchor, list, region }

    var feedback = VocalRound.Feedback.guided
    var source = Source.fixed
    var tolerance = VocalMatching.Tolerance.oneHundred
    var hold = VocalMatching.Hold.oneSecond
    var frequency = ""
    var low = ""
    var high = ""
    var list = ""

    func exercise(anchor: Double) -> VocalRound.Exercise? {
        func hz(_ value: String) -> Double? {
            guard let n = Double(value.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: ",", with: ".")), (65...1_000).contains(n) else { return nil }
            return n
        }
        let targets: VocalRound.Targets
        switch source {
        case .fixed:
            guard let value = hz(frequency) else { return nil }
            targets = .fixed(value)
        case .anchor:
            guard (65...1_000).contains(anchor) else { return nil }
            targets = .anchor(anchor)
        case .list, .region:
            guard let low = hz(low), let high = hz(high), low <= high else { return nil }
            if source == .region {
                targets = .region(low: low, high: high)
            } else {
                guard list.utf8.count <= 2048 else { return nil }
                let fields = list.split { $0 == "," || $0 == "，" || $0.isWhitespace }
                let values = fields.compactMap { hz(String($0)) }
                guard (1...32).contains(fields.count), fields.count == values.count,
                      values.allSatisfy({ (low...high).contains($0) }) else { return nil }
                targets = .list(values, low: low, high: high)
            }
        }
        return .matching(targets, tolerance, hold, feedback)
    }
}

struct MatchingFields: View {
    @Binding var setup: MatchingSetup
    let anchor: Double
    enum Field { case frequency, low, high, list }
    var editing: FocusState<Field?>.Binding
    private static let notes = (36...82).compactMap { try? Note(midi: $0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Feedback") {
                Picker("Feedback", selection: $setup.feedback) {
                    ForEach([VocalRound.Feedback.guided, .delayed, .unassisted], id: \.self) { value in
                        Text(value.title).tag(value)
                    }
                }
                .accessibilityIdentifier("vocal-feedback")
            }
            switch setup.feedback {
            case .guided: Text("One trial with live guidance and one optional replay.")
            case .delayed: Text("One trial. Feedback appears at the end.")
            case .unassisted: Text("Three trials. No cues or scores until the end.")
            }
            LabeledContent("Target source") {
                Picker("Target source", selection: $setup.source) {
                    Text("Single pitch").tag(MatchingSetup.Source.fixed)
                    if (65...1000).contains(anchor) {
                        Text("Saved anchor").tag(MatchingSetup.Source.anchor)
                    }
                    Text("Pitch list").tag(MatchingSetup.Source.list)
                    Text("Random range").tag(MatchingSetup.Source.region)
                }
            }
            switch setup.source {
            case .fixed:
                LabeledContent("Choose a note") {
                    Picker("Choose a note", selection: Binding(get: {
                        Self.notes.contains { String($0.frequency) == setup.frequency } ? setup.frequency : ""
                    }, set: { setup.frequency = $0 })) {
                        Text("Custom").tag("")
                        ForEach(Self.notes, id: \.midi) { note in
                            Text("\(note.name) · \(note.frequency, format: .number.precision(.fractionLength(2))) Hz")
                                .tag(String(note.frequency))
                        }
                    }
                }
                TextField("Target frequency (Hz)", text: $setup.frequency)
                    .focused(editing, equals: .frequency)
                    .keyboardType(.decimalPad).accessibilityIdentifier("vocal-frequency")
            case .anchor:
                Text("\(anchor, format: .number.precision(.fractionLength(2))) Hz")
            case .list, .region:
                TextField("Minimum (Hz)", text: $setup.low).keyboardType(.decimalPad)
                    .focused(editing, equals: .low)
                TextField("Maximum (Hz)", text: $setup.high).keyboardType(.decimalPad)
                    .focused(editing, equals: .high)
                if setup.source == .list {
                    TextField("Pitches in Hz, comma-separated", text: $setup.list, axis: .vertical)
                        .lineLimit(1...4)
                        .focused(editing, equals: .list)
                }
            }
            LabeledContent("Tolerance (cents)") {
                Picker("Tolerance (cents)", selection: $setup.tolerance) {
                    ForEach(VocalMatching.Tolerance.allCases, id: \.self) { value in
                        Text(verbatim: "±\(value.rawValue)").tag(value)
                    }
                }
            }
            LabeledContent("Stable hold") {
                Picker("Stable hold", selection: $setup.hold) {
                    ForEach(VocalMatching.Hold.allCases, id: \.self) { value in
                        Text("\(Double(value.rawValue) / 1000, format: .number) s").tag(value)
                    }
                }
            }
            Text("Hold within tolerance with a pitch spread of at most 45 cents.")
                .font(.footnote).foregroundStyle(Color.pitchMuted)
        }
        .onChange(of: anchor, initial: true) {
            if (65...1_000).contains(anchor), setup.frequency.isEmpty && setup.low.isEmpty {
                setup.source = .anchor
                setup.frequency = String(anchor)
                setup.low = String(anchor)
                setup.high = String(anchor)
            } else if setup.source == .anchor && !(65...1_000).contains(anchor) {
                setup.source = .fixed
                setup.frequency = ""
                setup.low = ""
                setup.high = ""
            }
        }
        .textFieldStyle(.roundedBorder)
        .pickerStyle(.menu)
        .controlSize(.large)
        .padding()
        .pitchPanel()
    }
}
