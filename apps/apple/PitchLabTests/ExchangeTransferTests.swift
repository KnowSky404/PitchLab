import Foundation
import Testing
@testable import PitchLab

private actor ExchangeServer: ManualTransport {
    private(set) var file: Data?
    private(set) var writes = 0
    private var revision = 1

    init(_ file: Data? = nil) { self.file = file }
    func advance() { revision += 1 }

    func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
        guard request.url?.absoluteString == "https://example.invalid/dav/pitchlab-direction.json"
        else { throw ManualError.destination }
        let etag = "\"rev\(revision)\""
        if request.httpMethod == "GET" {
            return ManualResponse(status: file == nil ? 404 : 200, headers: ["etag": etag], data: file ?? Data())
        }
        guard request.httpMethod == "PUT" else { throw ManualError.invalid }
        let accepted = file == nil ? request.value(forHTTPHeaderField: "If-None-Match") == "*"
            : request.value(forHTTPHeaderField: "If-Match") == etag
        guard accepted else { return ManualResponse(status: 412, headers: [:], data: Data()) }
        writes += 1
        file = request.httpBody
        advance()
        return ManualResponse(status: 204, headers: [:], data: Data())
    }
}

@MainActor
struct ExchangeTransferTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private func cleanup() { try? FileManager.default.removeItem(at: root) }

    private func rows() throws -> [ExchangeRow] {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let file = folder.appendingPathComponent("../../../shared/test-vectors/direction-exchange-v1.txt")
        return try DirectionExchange.decode(Data(contentsOf: file))
    }

    private func dav(_ server: ExchangeServer) throws -> ManualProvider {
        try ManualProvider(target: .webDAV(url: "https://example.invalid/dav/", user: "demo", password: "fixture"),
                           transport: server, scope: .exchange)
    }

    @Test func earlierAppleScoreAndWebTrialsSurviveBothDirectionsAndRelaunch() async throws {
        defer { cleanup() }
        let sample = try rows()
        let apple = try sample[0].appleEntry()
        let archive = ManualArchive(root: root)
        try archive.replace([apple])
        let oldFile = try ManualBackup.encode([apple])
        let store = HistoryStore(root: root)
        let server = ExchangeServer(try DirectionExchange.encode([sample[1]]))
        let provider = try dav(server)
        let push = try await ManualTransfer.preview(.upload, provider: provider, history: store)
        #expect(push.additions == 1 && push.summaryCount == 1)
        try await push.confirm(history: store)
        let mixed = try DirectionExchange.encode(sample)
        #expect(await server.file == mixed)
        #expect(store.sharedHistory.isEmpty)
        let pull = try await ManualTransfer.preview(.download, provider: provider, history: store)
        #expect(pull.additions == 1 && pull.trialCount == 1)
        try await pull.confirm(history: store)
        let next = HistoryStore(root: root)
        #expect(next.sharedHistory == [sample[1]])
        #expect(next.entries == [apple])
        let legacy = try ManualBackup.encode(next.manualRows())
        #expect(legacy == oldFile)
        for action in [ManualTransfer.Action.upload, .download] {
            let repeatPlan = try await ManualTransfer.preview(action, provider: provider, history: next)
            #expect(repeatPlan.additions == 0)
            try await repeatPlan.confirm(history: next)
        }
        #expect(await server.writes == 1)
        let another = ExchangeServer()
        let export = try await ManualTransfer.preview(.upload, provider: dav(another), history: next)
        try await export.confirm(history: next)
        #expect(await another.file == mixed)
        let receiver = HistoryStore(root: root.appending(path: "other"))
        let fromWeb = try await ManualTransfer.preview(.download, provider: dav(another), history: receiver)
        try await fromWeb.confirm(history: receiver)
        #expect(receiver.entries.isEmpty)
        #expect(receiver.sharedHistory.count == 2)
        #expect(try DirectionExchange.encode(receiver.transferRows(.exchange)) == mixed)
        #expect(try receiver.manualRows().isEmpty)
    }

    @Test func localAndAccountConflictsNeverImportPartialFiles() throws {
        defer { cleanup() }
        let sample = try rows()
        for name in ["device", "cache-A", "pending-B"] {
            let folder = root.appending(path: UUID().uuidString)
            let id = try #require(UUID(uuidString: sample[1].id))
            let collision = try #require(HistoryEntry(id: id, completedAt: sample[0].completedAt,
                                                      mode: .practice, level: 700, correct: 1))
            try HistoryFolder(url: folder.appending(path: name)).save(collision)
            let store = HistoryStore(root: folder)
            let before = try store.transferRows(.exchange)
            #expect(before.count == (name == "device" ? 1 : 0))
            #expect(throws: ManualError.conflict) { try store.importExchange(sample, expected: before) }
            #expect(HistoryStore(root: folder).sharedHistory.isEmpty)
            #expect(try store.transferRows(.exchange) == before)
        }
    }

    @Test func staleRevisionsAndWrongFileCannotWrite() async throws {
        defer { cleanup() }
        let sample = try rows()
        let apple = try sample[0].appleEntry()
        try HistoryFolder(url: root.appending(path: "device")).save(apple)
        let store = HistoryStore(root: root)
        let server = ExchangeServer(try DirectionExchange.encode([sample[1]]))
        for action in [ManualTransfer.Action.upload, .download] {
            let plan = try await ManualTransfer.preview(action, provider: dav(server), history: store)
            await server.advance()
            do {
                try await plan.confirm(history: store)
                Issue.record("Accepted stale revision")
            } catch { #expect(error as? ManualError == .conflict) }
        }
        #expect(await server.writes == 0)
        #expect(store.sharedHistory.isEmpty)
        let wrong = ExchangeServer(try ManualBackup.encode([apple]))
        do {
            _ = try await ManualTransfer.preview(.upload, provider: dav(wrong), history: store)
            Issue.record("Accepted legacy backup")
        } catch { #expect(error as? ManualError == .invalid) }
        #expect(await wrong.writes == 0)
        #expect(store.entries == [apple])
    }
}
