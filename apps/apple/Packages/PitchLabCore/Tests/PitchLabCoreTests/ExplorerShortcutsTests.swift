import PitchLabCore
import Testing

struct ExplorerShortcutsTests {
    @Test func keysFollowWebChromaticOrderAtEveryExplorerOctave() throws {
        let expected = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]
        for (index, key) in "awsedftgyhuj".enumerated() {
            #expect(ExplorerShortcuts.pitchClass(for: String(key)) == index)
            #expect(ExplorerShortcuts.pitchClass(for: key.uppercased()) == index)
            for octave in 2...6 {
                let note = try Note(midi: 12 * (octave + 1) + index)
                #expect(note.name == "\(expected[index])\(octave)")
                let shortcut = ExplorerShortcuts.key(for: note)
                #expect(shortcut == key.uppercased())
                #expect(ExplorerShortcuts.pitchClass(for: shortcut) == note.pitchClass)
            }
        }
    }

    @Test func ignoresUnsupportedAndComposedText() {
        for characters in ["", "k", "1", " ", "aw", "a\u{301}", "Ａ", "あ", "\n"] {
            #expect(ExplorerShortcuts.pitchClass(for: characters) == nil)
        }
    }
}
