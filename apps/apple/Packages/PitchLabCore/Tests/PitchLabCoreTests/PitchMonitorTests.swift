import Foundation
import Testing
@testable import PitchLabCore

struct PitchMonitorTests {
    private static let rate = 16_000.0

    private struct FakeSource {
        var monitor = PitchMonitor()
        var token: PitchMonitor.Token?
        var sampleIndex = 0
        var requestedStops = 0

        mutating func start() throws -> PitchMonitor.Token {
            _ = monitor.setForeground(true)
            guard case let .requestPermission(value) = monitor.requestStart() else { throw Failure.missingCommand }
            token = value
            sampleIndex = 0
            #expect(monitor.receive(.permission(value, granted: true)) == .startSource(value))
            #expect(monitor.receive(.started(value, sampleRate: PitchMonitorTests.rate)) == nil)
            return value
        }

        mutating func feed(samples: Int, hz: Double?) throws {
            let token = try #require(token)
            var remaining = samples
            while remaining > 0 {
                let count = min(remaining, 997)
                let input = (sampleIndex..<(sampleIndex + count)).map { index -> Float in
                    guard let hz else { return 0 }
                    return Float(0.35 * sin(2 * Double.pi * hz * Double(index) / PitchMonitorTests.rate))
                }
                #expect(monitor.receive(.samples(token, input)) == nil)
                sampleIndex += count
                remaining -= count
            }
        }

        mutating func setInactive() {
            if let token {
                if monitor.setForeground(false) == .stopSource(token) { requestedStops += 1 }
            }
        }

        enum Failure: Error { case missingCommand }
    }

    @Test
    func presentationExcludesPCMAndRejectsObsoleteAnalysis() throws {
        var control = PitchMonitor()
        _ = control.setForeground(true)
        guard case let .requestPermission(token)? = control.requestStart() else {
            throw FakeSource.Failure.missingCommand
        }
        _ = control.receive(.permission(token, granted: true))
        var worker = control
        _ = worker.receive(.started(token, sampleRate: Self.rate))
        let pcm = (0..<1600).map { Float(0.4 * sin(880 * Double.pi * Double($0) / Self.rate)) }
        _ = worker.receive(.samples(token, pcm))
        let update = worker.snapshot
        let labels = Mirror(reflecting: update).children.compactMap(\.label)
        #expect(labels == ["token", "phase", "trace", "current", "targetHz", "comfortableAnchorCandidateHz"])
        #expect(control.phase == .ready)
        #expect(control.setTarget(hz: 220) == true)
        let reading = try #require(control.presentation(of: update))
        #expect(reading.current?.note.name == "A4")
        let cents = try #require(reading.current?.targetErrorCents)
        #expect(abs(cents - 1200) < 10)
        #expect(control.setTarget(hz: nil) == true)
        #expect(control.presentation(of: update)?.current?.targetErrorCents == nil)
        _ = control.receive(.interrupted(token))
        #expect(control.presentation(of: update) == nil)
        guard case let .requestPermission(next)? = control.requestStart() else {
            throw FakeSource.Failure.missingCommand
        }
        _ = control.receive(.permission(next, granted: true))
        #expect(control.presentation(of: update) == nil)
        var nextWorker = control
        _ = nextWorker.receive(.started(next, sampleRate: Self.rate))
        let nextUpdate = nextWorker.snapshot
        #expect(control.presentation(of: nextUpdate) != nil)
        _ = control.stop()
        #expect(control.presentation(of: nextUpdate) == nil)
    }

    @Test
    func fakeSourceProducesBoundedTraceAndExplicitAnchorCandidate() throws {
        var fake = FakeSource()
        _ = try fake.start()
        #expect(fake.monitor.setTarget(hz: 220) == true)
        #expect(fake.monitor.setTarget(hz: .infinity) == false)
        try fake.feed(samples: 64 * 16 + 12 * 40 * 16, hz: 440)
        #expect(fake.monitor.comfortableAnchorCandidateHz == nil)
        try fake.feed(samples: 40 * 16, hz: 440)
        let candidate = try #require(fake.monitor.comfortableAnchorCandidateHz)
        #expect(abs(candidate - 440) < 1)
        let display = try #require(fake.monitor.current)
        #expect(display.note.name == "A4")
        let targetError = try #require(display.targetErrorCents)
        #expect(abs(targetError - 1200) < 10)
        try fake.feed(samples: 5600 * 16, hz: nil)
        #expect(fake.monitor.current == nil)
        #expect(fake.monitor.comfortableAnchorCandidateHz == nil)
        let first = try #require(fake.monitor.trace.first)
        let last = try #require(fake.monitor.trace.last)
        #expect(last.frequencyHz == nil)
        #expect(last.elapsedMilliseconds - first.elapsedMilliseconds <= 5_000)
        #expect(fake.monitor.trace.count <= 128)
    }

    @Test
    func cancellationDropsLateCallbacksAndDoesNotRestartOnReturn() throws {
        var fake = FakeSource()
        let old = try fake.start()
        try fake.feed(samples: 1024, hz: 440)
        #expect(fake.monitor.current != nil)
        fake.setInactive()
        #expect(fake.requestedStops == 1)
        #expect(fake.monitor.current == nil)
        #expect(fake.monitor.trace.isEmpty)
        #expect(fake.monitor.setForeground(true) == nil)
        #expect(fake.monitor.receive(.started(old, sampleRate: 16_000)) == nil)
        #expect(fake.monitor.receive(.samples(old, Array(repeating: 0.5, count: 1024))) == nil)
        #expect(fake.monitor.phase == .idle)
        let current = try fake.start()
        #expect(fake.monitor.receive(.interrupted(old)) == nil)
        #expect(fake.monitor.phase == .monitoring)
        #expect(fake.monitor.receive(.interrupted(current)) == .stopSource(current))
        #expect(fake.monitor.phase == .interrupted)
    }

    @Test
    func pendingPermissionAndInvalidRouteFailClosed() throws {
        var monitor = PitchMonitor()
        #expect(monitor.requestStart() == nil)
        #expect(monitor.setForeground(true) == nil)
        guard case let .requestPermission(pending) = monitor.requestStart() else {
            Issue.record("Expected explicit permission command")
            return
        }
        #expect(monitor.stop() == .stopSource(pending))
        #expect(monitor.receive(.permission(pending, granted: true)) == nil)
        guard case let .requestPermission(fresh) = monitor.requestStart() else {
            Issue.record("Expected new permission command")
            return
        }
        #expect(monitor.receive(.permission(fresh, granted: false)) == nil)
        #expect(monitor.phase == .denied)
        guard case let .requestPermission(route) = monitor.requestStart() else {
            Issue.record("Expected new permission command after denial")
            return
        }
        #expect(monitor.receive(.permission(route, granted: true)) == .startSource(route))
        #expect(monitor.receive(.started(route, sampleRate: .infinity)) == .stopSource(route))
        #expect(monitor.phase == .interrupted)
    }
}
