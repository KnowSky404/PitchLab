import Foundation

public enum PitchError: Error {
    case invalidFrequency
    case invalidMIDINote
}

/// A discrete note in the MIDI range, spelled with sharps and fixed-do syllables.
public struct Note: Equatable, Sendable {
    public let midi: Int
    public let frequency: Double
    public var pitchClass: Int { midi % 12 }
    public var octave: Int { midi / 12 - 1 }
    public var name: String { Self.names[pitchClass] + String(octave) }
    public var solfege: String { Self.syllables[pitchClass] }

    private static let names = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
    private static let syllables = ["Do", "Do♯", "Re", "Re♯", "Mi", "Fa", "Fa♯", "Sol", "Sol♯", "La", "La♯", "Si"]

    public init(midi: Int, tuning: Double = Pitch.tuningHz) throws {
        guard (0...127).contains(midi) else { throw PitchError.invalidMIDINote }
        self.midi = midi
        frequency = try Pitch.midiToHz(Double(midi), tuning: tuning)
    }
}

/// Twelve-tone equal temperament. Tuning specifies the frequency of A4 in Hz.
public enum Pitch {
    public static let tuningHz = 440.0

    private static func checkedHz(_ value: Double) throws -> Double {
        guard value.isFinite, value > 0 else { throw PitchError.invalidFrequency }
        return value
    }

    /// Preserve precision when the ratio is close to 1. Fall back to separate
    /// logarithms for extreme finite inputs whose quotient overflows or underflows.
    private static func octaves(_ actual: Double, _ target: Double) throws -> Double {
        let ratio = try checkedHz(actual) / checkedHz(target)
        return ratio.isNormal ? log2(ratio) : log2(actual) - log2(target)
    }

    /// Continuous MIDI can be fractional and extends beyond the named notes.
    public static func midiToHz(_ midi: Double, tuning: Double = tuningHz) throws -> Double {
        try checkedHz(checkedHz(tuning) * pow(2, (midi - 69) / 12))
    }

    public static func hzToMidi(_ frequency: Double, tuning: Double = tuningHz) throws -> Double {
        try 69 + 12 * octaves(frequency, tuning)
    }

    /// Match JavaScript Math.round at ties, including MIDI -0.5 mapping to C-1.
    public static func nearest(_ frequency: Double, tuning: Double = tuningHz) throws
        -> (note: Note, continuousMidi: Double, errorCents: Double)
    {
        let midi = try hzToMidi(frequency, tuning: tuning)
        let lower = midi.rounded(.down)
        let index = midi < lower + 0.5 ? lower : lower + 1
        guard let integer = Int(exactly: index) else { throw PitchError.invalidMIDINote }
        let note = try Note(midi: integer, tuning: tuning)
        return (note, midi, try cents(actual: frequency, target: note.frequency))
    }

    /// Positive is sharp. Preserve octave errors relative to the supplied target.
    public static func cents(actual: Double, target: Double) throws -> Double {
        try 1200 * octaves(actual, target)
    }

    public static func absoluteCents(actual: Double, target: Double) throws -> Double {
        try abs(cents(actual: actual, target: target))
    }

    public static func transpose(_ frequency: Double, byCents offset: Double) throws -> Double {
        try checkedHz(checkedHz(frequency) * pow(2, offset / 1200))
    }
}
