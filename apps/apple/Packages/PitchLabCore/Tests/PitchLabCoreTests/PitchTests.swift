import Foundation
import PitchLabCore
import Testing

private struct Vectors: Decodable {
    struct Tolerance: Decodable {
        let hz, midi, cents: Double
    }

    struct Spelling: Decodable {
        let midi, pitchClass, octave: Int
        let name, solfege: String
        let hz: Double
    }

    struct Nearest: Decodable {
        let hz, midi, errorCents: Double
        let nearestMidi: Int
    }

    struct Interval: Decodable {
        let targetHz, actualHz, cents: Double
    }

    let version: Int
    let tuningHz: Double
    let absoluteTolerance: Tolerance
    let notes: [Spelling]
    let nearest: [Nearest]
    let intervals: [Interval]
    let invalidHz, outsideNearestHz: [Double]
    let invalidNoteMidi: [Int]

    static func load() throws -> Self {
        // Host tests read the repository fixture directly. No copy in the app bundle.
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let file = directory.appendingPathComponent("../../../../../../shared/test-vectors/music-v1.json")
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: file))
    }
}

struct PitchTests {
    private let vectors: Vectors

    init() throws {
        vectors = try Vectors.load()
    }

    @Test func namedNotes() throws {
        #expect(vectors.version == 1)
        #expect(Pitch.tuningHz == vectors.tuningHz)
        for row in vectors.notes {
            let note = try Note(midi: row.midi)
            #expect(note.midi == row.midi)
            #expect(note.name == row.name)
            #expect(note.solfege == row.solfege)
            #expect(note.pitchClass == row.pitchClass)
            #expect(note.octave == row.octave)
            #expect(abs(note.frequency - row.hz) <= vectors.absoluteTolerance.hz)
            let midi = try Pitch.hzToMidi(row.hz)
            #expect(abs(midi - Double(row.midi)) <= vectors.absoluteTolerance.midi)
        }
    }

    @Test func nearestNotes() throws {
        for row in vectors.nearest {
            let result = try Pitch.nearest(row.hz)
            #expect(result.note.midi == row.nearestMidi)
            #expect(abs(result.continuousMidi - row.midi) <= vectors.absoluteTolerance.midi)
            #expect(abs(result.errorCents - row.errorCents) <= vectors.absoluteTolerance.cents)
            let frequency = try Pitch.midiToHz(row.midi)
            #expect(abs(frequency - row.hz) <= vectors.absoluteTolerance.hz)
        }
    }

    @Test func targetIntervals() throws {
        for row in vectors.intervals {
            let signed = try Pitch.cents(actual: row.actualHz, target: row.targetHz)
            let magnitude = try Pitch.absoluteCents(actual: row.actualHz, target: row.targetHz)
            let shifted = try Pitch.transpose(row.targetHz, byCents: row.cents)
            #expect(abs(signed - row.cents) <= vectors.absoluteTolerance.cents)
            #expect(abs(magnitude - abs(row.cents)) <= vectors.absoluteTolerance.cents)
            #expect(abs(shifted - row.actualHz) <= vectors.absoluteTolerance.hz)
        }
    }

    @Test func invalidInputs() {
        let nonfinite = [Double.nan, .infinity, -.infinity]
        for value in vectors.invalidHz + nonfinite {
            #expect(throws: PitchError.invalidFrequency) { try Pitch.hzToMidi(value) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.nearest(value) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.nearest(440, tuning: value) }
            #expect(throws: PitchError.invalidFrequency) { try Note(midi: 69, tuning: value) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.cents(actual: value, target: 440) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.cents(actual: 440, target: value) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.transpose(value, byCents: 0) }
        }
        for midi in vectors.invalidNoteMidi {
            #expect(throws: PitchError.invalidMIDINote) { try Note(midi: midi) }
        }
        for hz in vectors.outsideNearestHz {
            #expect(throws: PitchError.invalidMIDINote) { try Pitch.nearest(hz) }
        }
        for value in nonfinite + [1e9, -1e9] {
            #expect(throws: PitchError.invalidFrequency) { try Pitch.midiToHz(value) }
            #expect(throws: PitchError.invalidFrequency) { try Pitch.transpose(440, byCents: value) }
        }
    }

    @Test func alternateTuningAndRoundTrip() throws {
        let reference = try Pitch.nearest(442, tuning: 442)
        #expect(reference.note.midi == 69)
        #expect(reference.note.frequency == 442)
        #expect(reference.errorCents == 0)
        for midi in stride(from: 0.0, through: 127, by: 0.25) {
            let frequency = try Pitch.midiToHz(midi)
            let result = try Pitch.hzToMidi(frequency)
            #expect(abs(result - midi) <= vectors.absoluteTolerance.midi)
        }
    }

    @Test func extremeRatios() throws {
        let small = Double.leastNonzeroMagnitude
        let large = Double.greatestFiniteMagnitude
        let high = try Pitch.cents(actual: large, target: small)
        let low = try Pitch.cents(actual: small, target: large)
        #expect(high.isFinite && high > 0)
        #expect(low == -high)
        #expect(throws: PitchError.invalidMIDINote) { try Pitch.nearest(small) }
        #expect(throws: PitchError.invalidMIDINote) { try Pitch.nearest(large) }
    }
}
