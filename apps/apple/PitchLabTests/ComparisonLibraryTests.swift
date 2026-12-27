import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

@MainActor @Suite(.serialized)
struct ComparisonLibraryTests {
    typealias Library = ComparisonLibrary
    typealias Row = ComparisonRecord
    private enum Fault: Error { case readback }

    private func sample(id: UUID = UUID(), gain: Bool = true) throws -> Row {
        var r = try ComparisonRound(exercise: gain ? .gain : .pitch(.one), mode: .practice, volume: 35) { 0 }
        for i in 0..<12 {
            if i > 0 { try r.more() }
            try r.ended(at: Double(i * 1500 + 1100))
            try r.answer(.first, at: Double(i * 1500 + 1200))
        }
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        return try Row.completed(r, id: id, version: "0.1.0", rate: 48000, start: start,
                                 end: start.addingTimeInterval(18), elapsed: 18000)
    }

    private func fixture(_ test: (Library, URL) async throws -> Void) async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = root.appending(path: "legacy.json")
        let marker = Data("untouched".utf8)
        try marker.write(to: outside)
        let folder = root.appending(path: "comparisons")
        try await test(Library(folder: folder), folder.appending(path: "attempts-v1.json"))
        #expect(try Data(contentsOf: outside) == marker)
    }

    @Test func reviewedInsertRestoreSelectionDeleteAndClear() async throws {
        try await fixture { library, file in
            let empty = try await library.read()
            #expect(empty.rows.isEmpty && !FileManager.default.fileExists(atPath: file.path))
            let id = UUID()
            let a = try sample(id: id)
            let b = try sample(gain: false)
            let first = try library.review(.save(a), in: empty)
            #expect(try library.confirm(first) == nil)
            #expect(throws: Error.self) { try library.confirm(first) }
            let stored = try await Library(folder: library.folder).read()
            #expect(stored.rows.map(\.wire) == [a.wire])
            let one = try await library.read()
            let duplicate = try library.review(.save(a), in: one)
            #expect(duplicate.count == 0 && duplicate.duplicates == 1)
            #expect(throws: Error.self) { try library.confirm(duplicate) }
            #expect(throws: Error.self) { try library.review(.restore([b, b]), in: one) }
            let conflict = try sample(id: id, gain: false)
            #expect(throws: Error.self) { try library.review(.restore([b, conflict]), in: one) }
            let merge = try library.review(.restore([a, b]), in: one)
            #expect(merge.count == 1 && merge.duplicates == 1)
            _ = try library.confirm(merge)
            let both = try await library.read()
            let export = try library.review(.export([a.id]), in: both)
            let bytes = try #require(try library.confirm(export))
            #expect(try Row.read(bytes).map(\.wire) == [a.wire])
            #expect(throws: Error.self) { try library.confirm(export) }
            #expect(throws: Error.self) { try library.review(.export([]), in: both) }
            let remove = try library.review(.delete(a.id), in: both)
            let stale = try library.review(.clear, in: both)
            _ = try library.confirm(remove)
            #expect(throws: Error.self) { try library.confirm(stale) }
            let remaining = try await library.read()
            #expect(remaining.rows.map(\.id) == [b.id])
            _ = try library.confirm(library.review(.clear, in: remaining))
            #expect(try Row.read(Data(contentsOf: file)).isEmpty)
        }
    }

    @Test func protectionLossAndUnexpectedSiblingsFailClosed() async throws {
        try await fixture { library, file in
            let row = try sample()
            let insert = try library.review(.save(row), in: await library.read())
            var path = library.folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = false
            try path.setResourceValues(values)
            #expect(throws: Error.self) { try library.confirm(insert) }
            #expect(!FileManager.default.fileExists(atPath: file.path))

            let outside = path.appending(path: "other")
            let marker = Data("preserve".utf8)
            let retried = try library.review(.save(row), in: await library.read())
            #expect(throws: Error.self) {
                try library.confirm(retried) { try marker.write(to: outside) }
            }
            #expect(try Data(contentsOf: outside) == marker)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            try FileManager.default.removeItem(at: outside)

            _ = try library.confirm(library.review(.save(row), in: await library.read()))
            let before = try Data(contentsOf: file)
            let clear = try library.review(.clear, in: await library.read())
            #expect(throws: Error.self) {
                try library.confirm(clear) { try marker.write(to: outside) }
            }
            #expect(try Data(contentsOf: file) == before)
            #expect(try Data(contentsOf: outside) == marker)
        }
    }

    @Test func unverifiedFirstPublicationNeverRemovesAnotherWriter() async throws {
        try await fixture { library, file in
            let insert = try library.review(.save(sample()), in: await library.read())
            let other = try Row.backup([sample(gain: false)])
            #expect(throws: ManualError.uncertain) {
                try library.confirm(insert) { try other.write(to: file, options: .atomic) }
            }
            #expect(try Data(contentsOf: file) == other)
        }
    }

    @Test func rollbackAndForeignReplacement() async throws {
        try await fixture { library, file in
            let row = try sample()
            let empty = try await library.read()
            let insert = try library.review(.save(row), in: empty)
            #expect(throws: Fault.self) { try library.confirm(insert) { throw Fault.readback } }
            #expect(!FileManager.default.fileExists(atPath: file.path))
            _ = try library.confirm(library.review(.save(row), in: await library.read()))
            let one = try await library.read()
            let prior = try Data(contentsOf: file)
            let replace = try library.review(.clear, in: one)
            #expect(throws: Fault.self) { try library.confirm(replace) { throw Fault.readback } }
            #expect(try Data(contentsOf: file) == prior)
            let fresh = try await library.read()
            let superseded = try library.review(.clear, in: fresh)
            try prior.write(to: file, options: .atomic)
            #expect(throws: Error.self) { try library.confirm(superseded) }
            let foreign = try Row.backup([sample(gain: false)])
            let clear = try library.review(.clear, in: await library.read())
            #expect(throws: ManualError.uncertain) {
                try library.confirm(clear) {
                    try foreign.write(to: file, options: .atomic)
                    throw Fault.readback
                }
            }
            #expect(try Data(contentsOf: file) == foreign)
            // Unknown displaced data blocks the next review. Never prune it automatically.
            await #expect(throws: Error.self) { try await library.read() }
        }
    }

    @Test func rejectsCorruptionLinksAndCapacityWithoutPruning() async throws {
        try await fixture { library, file in
            let empty = try await library.read()
            let rows = try (0..<256).map { _ in try sample() }
            _ = try library.confirm(library.review(.restore(rows), in: empty))
            let full = try await library.read()
            let old = try Data(contentsOf: file)
            #expect(old.count > DirectionExchange.limit)
            #expect(try DirectionFileInput.verifiedBytes(file, maximum: Row.limit) == old)
            #expect(throws: Error.self) { try DirectionFileInput.verifiedBytes(file) }
            #expect(throws: Error.self) { try library.review(.save(sample()), in: full) }
            #expect(try Data(contentsOf: file) == old)
            let fm = FileManager.default
            let link = library.folder.deletingLastPathComponent().appending(path: "linked")
            try fm.linkItem(at: file, to: link)
            await #expect(throws: Error.self) { try await library.read() }
            try fm.removeItem(at: file)
            try fm.createSymbolicLink(at: file, withDestinationURL: link)
            await #expect(throws: Error.self) { try await library.read() }
            try fm.removeItem(at: file)
            try Data("{}".utf8).write(to: file)
            await #expect(throws: Error.self) { try await library.read() }
            #expect(try Data(contentsOf: link) == old)
        }
    }

    private func settle(_ access: ComparisonAccess) async throws {
        let until = ContinuousClock.now + .seconds(8)
        while access.busy && ContinuousClock.now < until { try await Task.sleep(for: .milliseconds(10)) }
        try #require(!access.busy)
    }

    @Test func revokedIntentsAndRetry() async throws {
        try await fixture { library, file in
            let access = ComparisonAccess(library: library)
            let row = try sample()
            @MainActor func grant(_ save: Row?) {
                access.consent(true, volume: 0.35, from: access.token)
                access.read(save: save, from: access.token, volume: 0.35)
            }
            @MainActor func send(_ action: ComparisonAccess.Action) {
                access.send(action, from: access.token, volume: 0.35)
            }
            access.read(save: row, from: access.token, volume: 0.35)
            #expect(access.plan == nil && !access.busy)
            grant(row)
            access.revoke()
            await Task.yield()
            #expect(access.plan == nil && !access.allowed)
            grant(row)
            try await settle(access)
            let initial = try #require(access.plan)
            let old = access.token
            send(.cancel)
            grant(row)
            try await settle(access)
            access.confirm(initial.id, from: old, volume: 0.35)
            #expect(!FileManager.default.fileExists(atPath: file.path))
            let second = try #require(access.plan)
            access.confirm(second.id, from: access.token, volume: 0.4)
            #expect(!access.allowed && !FileManager.default.fileExists(atPath: file.path))
            grant(row)
            try await settle(access)
            let save = try #require(access.plan)
            access.confirm(save.id, from: access.token, volume: 0.35)
            #expect(access.notice == .saved && !access.allowed)
            grant(row)
            try await settle(access)
            #expect(access.notice == .present && access.plan == nil)
            grant(nil)
            try await settle(access)
            send(.select(row.id, true))
            #expect(access.selection == [row.id])
            let previous = access.token
            send(.filter(.pitch(.one), nil))
            access.send(.exportSelection, from: previous, volume: 0.35)
            #expect(access.visible.isEmpty && access.selection.isEmpty && access.plan == nil)
            send(.exportAll)
            let plan = try #require(access.plan)
            let intent = access.token
            send(.cancel)
            access.confirm(plan.id, from: intent, volume: 0.35)
            #expect(access.document == nil)
            grant(nil)
            try await settle(access)
            send(.clear)
            let stale = try #require(access.plan)
            _ = try library.confirm(library.review(.save(sample()), in: await library.read()))
            access.confirm(stale.id, from: access.token, volume: 0.35)
            #expect(access.snapshot == nil && !access.allowed)
            #expect(try Row.read(Data(contentsOf: file)).count == 2)
        }
    }
}
