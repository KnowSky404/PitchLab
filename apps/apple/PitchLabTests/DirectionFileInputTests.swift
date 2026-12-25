import Foundation
import Testing
@testable import PitchLab

struct DirectionFileInputTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)

    private func makeSample() throws -> URL {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let fixture = folder.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sample = root.appending(path: "selected.json")
        try Data(contentsOf: fixture).write(to: sample)
        return sample
    }

    @Test func previewRetainsExactSourcesWithoutReopeningTheSelection() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try makeSample()
        let original = try DirectionExchange.decode(Data(contentsOf: selected))
        let rows = try await DirectionFileInput.load(selected)
        try Data("{}".utf8).write(to: selected, options: .atomic)
        #expect(rows == original)
        #expect(rows.count == 2)
        #expect(try DirectionExchange.encode(rows) == DirectionExchange.encode(original))
        await #expect(throws: ManualError.invalid) { try await DirectionFileInput.load(selected) }
    }

    @Test func rejectsLinksAndFoldersIncludingIntermediateComponents() async throws {
        let manager = FileManager.default
        defer { try? manager.removeItem(at: root) }
        let selected = try makeSample()
        let alias = root.appending(path: "alias.json")
        let directory = root.appending(path: "folder")
        let dangling = root.appending(path: "dangling.json")
        try manager.createSymbolicLink(at: alias, withDestinationURL: selected)
        try manager.createSymbolicLink(at: directory, withDestinationURL: root)
        try manager.createSymbolicLink(at: dangling, withDestinationURL: root.appending(path: "missing"))
        for invalid in [alias, directory.appending(path: "selected.json"), dangling, root] {
            await #expect(throws: ManualError.invalid) { try await DirectionFileInput.load(invalid) }
        }
        try manager.linkItem(at: selected, to: root.appending(path: "second.json"))
        await #expect(throws: ManualError.invalid) { try await DirectionFileInput.load(selected) }
    }

    @Test func rejectsOversizeAndWrongContractsBeforePresentingRows() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let selected = try makeSample()
        try Data(repeating: 65, count: DirectionExchange.limit + 1).write(to: selected)
        await #expect(throws: ManualError.tooLarge) { try await DirectionFileInput.load(selected) }
        for data in [Data(), try ManualBackup.encode([]), Data(#"{"schemaVersion":1,"sessions":[]}"#.utf8)] {
            try data.write(to: selected)
            await #expect(throws: ManualError.invalid) { try await DirectionFileInput.load(selected) }
        }
    }
}
