import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

struct MonitorAudioRestorationTests {
    private enum Route { case playback, record, foreign }
    private enum Failure: Error { case expected }

    @Test
    func restoresCategoryAfterFailedActivation() {
        var route = Route.playback
        var deactivations = 0
        var restore = MonitorAudioRestoration(original: route)
        #expect(throws: Failure.expected) {
            try restore.activate(
                desired: .record, read: { route }, apply: { route = $0 },
                activate: { throw Failure.expected }
            )
        }
        #expect(route == .record)
        let ended = restore.restore(
            ownsLease: { true }, read: { route }, deactivate: { deactivations += 1 }, apply: { route = $0 }
        )
        #expect(ended)
        #expect(route == .playback)
        #expect(deactivations == 1)
    }

    @Test
    func reportsDeactivationErrorButStillRestoresCategory() throws {
        var route = Route.playback
        var restore = MonitorAudioRestoration(original: route)
        try restore.activate(desired: .record, read: { route }, apply: { route = $0 }, activate: {})
        let ended = restore.restore(
            ownsLease: { true }, read: { route }, deactivate: { throw Failure.expected }, apply: { route = $0 }
        )
        #expect(!ended)
        #expect(route == .playback)
    }

    @Test
    func doesNotChangeForeignLeaseOrConfiguration() throws {
        for ownLease in [false, true] {
            var route = Route.playback
            var calls = 0
            var restore = MonitorAudioRestoration(original: route)
            try restore.activate(desired: .record, read: { route }, apply: { route = $0 }, activate: {})
            if ownLease { route = .foreign }
            let ended = restore.restore(
                ownsLease: { ownLease }, read: { route }, deactivate: { calls += 1 }, apply: { route = $0; calls += 1 }
            )
            #expect(!ended)
            #expect(calls == 0)
        }
    }
}

struct MonitorMailboxTests {
    @Test func copiesOnlyContiguousInputAndRejectsGaps() {
        let mailbox = MonitorMailbox()
        var frame: [Float] = [0.5, 0.2]
        frame.withUnsafeBufferPointer { mailbox.offer($0, sampleTime: 0) }
        frame[0] = 0
        frame.withUnsafeBufferPointer { mailbox.offer($0, sampleTime: 2) }
        guard case .samples(let pcm) = mailbox.take() else { Issue.record("Missing copied samples"); return }
        #expect(pcm == [0.5, 0.2, 0, 0.2])
        frame.withUnsafeBufferPointer { mailbox.offer($0, sampleTime: 5) }
        guard case .lost = mailbox.take() else { Issue.record("Gap accepted"); return }
    }

    @Test func invalidationAndClockOverflowDiscardPendingAudio() {
        for time in [Int64.max, 0] {
            let mailbox = MonitorMailbox()
            [Float(0.4)].withUnsafeBufferPointer { mailbox.offer($0, sampleTime: time) }
            if time == 0 { mailbox.invalidate() }
            guard case .lost = mailbox.take() else { Issue.record("Lost samples exposed"); return }
        }
    }
}

struct MonitorAnalysisTests {
    @Test(arguments: [48_000, 96_000])
    func oversizedTapMatchesSmallerChunks(rate: Int) async throws {
        var monitor = PitchMonitor()
        _ = monitor.setForeground(true)
        guard case let .requestPermission(token)? = monitor.requestStart() else {
            Issue.record("No permission request")
            return
        }
        _ = monitor.receive(.permission(token, granted: true))
        let analysis = try #require(MonitorAnalysis(monitor, token: token, sampleRate: Double(rate)))
        _ = monitor.receive(.started(token, sampleRate: Double(rate)))
        let box = MonitorMailbox()
        let pcm = (0..<(rate / 10)).map { Float(sin(880 * Double.pi * Double($0) / Double(rate)) * 0.4) }
        pcm.withUnsafeBufferPointer { box.offer($0, sampleTime: 0) }
        guard case .reading(let result) = await analysis.drain(box, token: token) else {
            Issue.record("Lost a valid tap")
            return
        }
        guard case .empty = await analysis.drain(box, token: token) else {
            Issue.record("Reused a tap")
            return
        }
        for offset in stride(from: 0, to: pcm.count, by: 800) {
            _ = monitor.receive(.samples(token, Array(pcm[offset..<(offset + 800)])))
        }
        #expect(result.current?.note.name == "A4")
        #expect(result.trace == monitor.trace)
        let excess = Array(repeating: Float.zero, count: MonitorMailbox.capacity + 1)
        excess.withUnsafeBufferPointer { box.offer($0, sampleTime: Int64(pcm.count)) }
        guard case .lost = await analysis.drain(box, token: token) else { Issue.record("Overflow ignored"); return }
    }
}
