import Foundation

/// User descriptions for a single completed native round. No device identifiers
/// or audio route information are collected automatically.
struct VocalConditions: Codable, Equatable {
    var version = 1
    var device = ""
    var system = ""
    var output = ""
    var microphone = ""
    var volume = ""
    var noise = ""
    var notes = ""

    private var environment: [String] { [device, system, output, microphone, volume, noise] }
    private var fields: [String] { environment + [notes] }

    static func == (lhs: Self, rhs: Self) -> Bool {
        // Swift's canonical string equality would merge differently entered descriptions.
        lhs.version == rhs.version && lhs.fields.elementsEqual(rhs.fields) { $0.utf8.elementsEqual($1.utf8) }
    }

    private func present(_ text: String) -> Bool {
        text.unicodeScalars.contains { !$0.properties.isWhitespace && !$0.properties.isDefaultIgnorableCodePoint }
    }

    var complete: Bool { environment.allSatisfy(present) }

    var valid: Bool {
        version == 1 && fields.contains(where: present) && fields.allSatisfy { text in
            text.utf16.count <= 150 && !text.unicodeScalars.contains {
                CharacterSet.newlines.contains($0) || $0.properties.generalCategory == .control ||
                $0.properties.isBidiControl
            }
        }
    }

    var reusable: Self? {
        var copy = self
        copy.notes = ""
        return copy.valid ? copy : nil
    }
}

/// Descriptive history only. The input is the verified private summary file,
/// never a Web import, provider projection or an active practice session.
struct VocalComparison {
    struct Point {
        let date: Date
        let responses: Int
        let measurable: Int
        let successful: Int
        let coverage: Double
        let deviations: [Double]
        let errors: [Double]
        let initialErrors: [Double]
        let qualificationTimes: [Double]
        let directions: [Bool]

        init(_ row: VocalSummary) {
            self.init(row, indicators: row.indicators)
        }

        init(_ row: VocalSummary, indicators: VocalIndicators?) {
            date = row.date
            responses = row.trials.count
            measurable = row.measurable
            successful = row.successful
            coverage = row.trials.map(\.coverage).reduce(0, +) / Double(responses)
            let scored = row.trials.filter { $0.outcome != .unmeasurable }
            deviations = scored.compactMap(\.sdCents)
            errors = scored.compactMap(\.meanAbsoluteCents)
            // Evidence is kept per trial. Missing readings have no weight in a mean.
            let readings = indicators?.readings ?? []
            initialErrors = readings.compactMap { $0.initialCents.map(abs) }
            qualificationTimes = readings.compactMap(\.qualifiedMs)
            directions = readings.compactMap(\.directionCorrect)
        }
    }

    static func points(through selected: VocalSummary, in rows: [VocalSummary]) -> [Point] {
        guard selected.localConditions?.complete == true, selected.setupEvidence != nil,
              rows.contains(selected), Set(rows.map(\.id)).count == rows.count,
              rows.allSatisfy(\.valid) else { return [] }
        let prior = rows.filter { row in
            row.date < selected.date && row.mode == selected.mode && row.motion == selected.motion &&
            row.tolerance == selected.tolerance && row.holdMs == selected.holdMs &&
            row.setupEvidence == selected.setupEvidence && row.localConditions == selected.localConditions &&
            row.trials.elementsEqual(selected.trials) {
                $0.replayed == $1.replayed && $0.targetHz == $1.targetHz
            }
        }.sorted { $0.date > $1.date }
        guard !prior.isEmpty else { return [] }
        return prior.prefix(4).reversed().map(Point.init) + [Point(selected)]
    }
}
