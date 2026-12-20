import Foundation
import Testing
@testable import PitchLabCore

struct PitchCaptureSessionTests {
    @Test
    func fakeCallbacksRequireForegroundExplicitStartAndFreshPermission() throws {
        var session = PitchCaptureSession()
        #expect(session.requestStart() == nil)
        session.setForeground(true)
        #expect(session.phase == .idle)
        let canceledRequest = session.requestStart()
        let canceled = try #require(canceledRequest)
        #expect(session.requestStart() == nil)
        #expect(try session.begin(canceled, sampleRate: 48_000) == false)
        session.setForeground(false)
        session.setForeground(true)
        #expect(session.resolvePermission(canceled, granted: true) == false)
        let deniedRequest = session.requestStart()
        let denied = try #require(deniedRequest)
        #expect(session.resolvePermission(denied, granted: false) == false)
        #expect(session.phase == .denied)
        let currentRequest = session.requestStart()
        let current = try #require(currentRequest)
        #expect(session.resolvePermission(canceled, granted: true) == false)
        var foreignSession = PitchCaptureSession()
        foreignSession.setForeground(true)
        #expect(foreignSession.requestStart() != current)
        #expect(foreignSession.resolvePermission(current, granted: true) == false)
        #expect(session.resolvePermission(current, granted: true) == true)
        #expect(try session.begin(current, sampleRate: 48_000) == true)
        #expect(try session.accept([0, 0, 0], token: canceled).isEmpty)
        session.interrupt(canceled)
        #expect(session.phase == .monitoring)
        session.interrupt(current)
        #expect(session.phase == .interrupted)
        #expect(try session.accept([0, 0, 0], token: current).isEmpty)
        #expect(try session.begin(current, sampleRate: 48_000) == false)
    }

    @Test
    func exactWindowsAcrossChunkEdgesWithRollingTimestamps() throws {
        let rate = 44_100.0
        var detector = try PitchDetector(sampleRate: rate)
        let frame = detector.frameSampleCount
        let hop = detector.hopSampleCount
        let input = (0..<(frame + 2 * hop)).map { Float(0.4 * sin(2 * Double.pi * 440 * Double($0) / rate)) }
        var session = PitchCaptureSession()
        session.setForeground(true)
        let tokenRequest = session.requestStart()
        let token = try #require(tokenRequest)
        #expect(session.resolvePermission(token, granted: true) == true)
        #expect(try session.begin(token, sampleRate: rate) == true)
        #expect(try session.accept(Array(input[..<(frame - 1)]), token: token).isEmpty)
        let reading = try session.accept(Array(input[(frame - 1)...]), token: token)
        #expect(reading.count == 3)
        for (index, item) in reading.enumerated() {
            let start = index * hop
            #expect(item.elapsedMilliseconds == Double(start + frame) * 1000 / rate)
            #expect(try item.measurement == detector.analyze(Array(input[start..<(start + frame)])))
        }
        session.stop()
        let restartedRequest = session.requestStart()
        let restarted = try #require(restartedRequest)
        #expect(session.resolvePermission(restarted, granted: true) == true)
        #expect(try session.begin(restarted, sampleRate: rate) == true)
        #expect(try session.accept(Array(input[..<(frame - 1)]), token: restarted).isEmpty)
        let resumed = try #require(try session.accept([0], token: restarted).first)
        #expect(resumed.elapsedMilliseconds == Double(frame) * 1000 / rate)
    }

    @Test
    func untrustedFormatOrOverflowStopsWithoutBridgingLostSamples() throws {
        var session = PitchCaptureSession()
        session.setForeground(true)
        let invalidRequest = session.requestStart()
        let invalid = try #require(invalidRequest)
        #expect(session.resolvePermission(invalid, granted: true) == true)
        #expect(throws: PitchDetector.InputError.unsupportedSampleRate) {
            try session.begin(invalid, sampleRate: .infinity)
        }
        #expect(session.phase == .interrupted)
        let tokenRequest = session.requestStart()
        let token = try #require(tokenRequest)
        #expect(session.resolvePermission(token, granted: true) == true)
        #expect(try session.begin(token, sampleRate: 48_000) == true)
        #expect(throws: PitchCaptureSession.InputError.oversizedChunk) {
            try session.accept(Array(repeating: 0, count: PitchCaptureSession.maxChunkSamples + 1), token: token)
        }
        #expect(session.phase == .interrupted)
        #expect(try session.accept(Array(repeating: 0, count: 3072), token: token).isEmpty)
    }
}
