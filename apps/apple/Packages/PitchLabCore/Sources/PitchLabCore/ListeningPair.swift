public enum ListeningPhase: Sendable { case playing, ready, next, done }
public enum ListeningError: Error { case transition, note, randomness }

public struct ListeningPair: Equatable, Sendable {
    public let firstHz, secondHz: Double

    init(_ first: Double, _ second: Double) {
        firstHz = first
        secondHz = second
    }
}
