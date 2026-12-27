#if DEBUG
import Foundation

/// Only a simulator UI test with its own temporary history can select silent output.
enum SilentDirectionPlayback {
    static let session: String? = {
        #if targetEnvironment(simulator)
        let process = ProcessInfo.processInfo
        return sessionID(arguments: process.arguments, history: process.environment["PITCHLAB_TEST_HISTORY"])
        #else
        return nil
        #endif
    }()

    static func sessionID(arguments: [String], history: String?) -> String? {
        guard let history, UUID(uuidString: history) != nil,
              arguments.contains("--pitchlab-silent-direction=" + history) else { return nil }
        return history
    }

    static var comparison: Bool {
        guard let session else { return false }
        return ProcessInfo.processInfo.arguments.contains("--pitchlab-silent-comparison=" + session)
    }

    static var listening: Bool {
        guard let session else { return false }
        return ProcessInfo.processInfo.arguments.contains("--pitchlab-silent-listening=" + session)
    }

    static var gapPractice: Bool {
        guard let session else { return false }
        return ProcessInfo.processInfo.arguments.contains("--pitchlab-silent-gaps=" + session)
    }

    static var rhythm: Bool {
        guard let session else { return false }
        return ProcessInfo.processInfo.arguments.contains("--pitchlab-silent-rhythm=" + session)
    }

    enum Failure: Error { case timedOut }

    /// Rhythm uses the same full-buffer deadline as the production scheduler.
    static func waitForPair(duration: Duration = .seconds(1), deadline: Duration = .seconds(4)) async throws {
        #if targetEnvironment(simulator)
        // Cancellation tests must never pass just because the one-second
        // simulation completed while XCTest was switching tabs or apps.
        if let session, ProcessInfo.processInfo.arguments.contains("--pitchlab-wait-for-stop=" + session) {
            try await Task.sleep(for: .seconds(20))
            throw Failure.timedOut
        }
        #endif
        let start = ContinuousClock.now
        try await Task.sleep(for: duration)
        try Task.checkCancellation()
        try checkDeadline(elapsed: start.duration(to: .now), deadline: deadline)
    }

    static func checkDeadline(elapsed: Duration, deadline: Duration = .seconds(4)) throws {
        if elapsed >= deadline { throw Failure.timedOut }
    }
}
#endif
