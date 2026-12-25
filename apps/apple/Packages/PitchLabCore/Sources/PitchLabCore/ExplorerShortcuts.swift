/// Mirrors the Web Explorer's character shortcuts in chromatic order C–B.
/// Keyboard focus, modifier handling, and playback belong to the app layer.
public enum ExplorerShortcuts {
    public static let keys = "awsedftgyhuj"

    /// The display letter follows the pitch class across all five octaves.
    public static func key(for note: Note) -> String {
        keys[keys.index(keys.startIndex, offsetBy: note.pitchClass)].uppercased()
    }

    public static func pitchClass(for characters: String) -> Int? {
        guard characters.utf8.count == 1, let character = characters.lowercased().first,
              let index = keys.firstIndex(of: character) else { return nil }
        return keys.distance(from: keys.startIndex, to: index)
    }
}
