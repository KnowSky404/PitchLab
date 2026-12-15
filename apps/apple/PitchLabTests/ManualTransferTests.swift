import Foundation
import PitchLabCore
import Testing
@testable import PitchLab

private actor ManualServer: ManualTransport {
    private var file: Data?
    private(set) var writes = 0
    private var cancelOnReply = false

    func cancelNextReply() { cancelOnReply = true }

    init(_ rows: [HistoryEntry]? = nil) throws {
        file = try rows.map(ManualBackup.encode)
    }

    func change(_ rows: [HistoryEntry]) throws { file = try ManualBackup.encode(rows) }

    func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
        // Cancel the caller after the server handles a request but before
        // the response becomes visible, including for successful writes.
        defer {
            if cancelOnReply {
                cancelOnReply = false
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        if request.httpMethod == "PUT" {
            writes += 1
            file = request.httpBody
            return ManualResponse(status: 204, headers: [:], data: Data())
        }
        return ManualResponse(status: file == nil ? 404 : 200, headers: ["etag": "\"v1\""], data: file ?? Data())
    }
}

@MainActor
struct ManualTransferTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private func cleanup() { try? FileManager.default.removeItem(at: root) }
    private func row(id: UUID = UUID(), score: Int = 5) throws -> HistoryEntry {
        try #require(HistoryEntry(id: id, completedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  mode: .practice, level: 700, correct: score))
    }

    private func dav(_ server: ManualServer) throws -> ManualProvider {
        try ManualProvider(target: .webDAV(url: "https://example.invalid/", user: "fixture", password: "test"),
                           transport: server)
    }

    @Test func previewIsReadOnlyAndRepeatedDownloadSurvivesRestart() async throws {
        defer { cleanup() }
        let first = try row()
        let second = try row()
        try HistoryFolder(url: root.appending(path: "device")).save(first)
        let store = HistoryStore(root: root)
        let server = try ManualServer([first, second])
        let provider = try dav(server)
        let plan = try await ManualTransfer.preview(.download, provider: provider, history: store)
        #expect(plan.additions == 1)
        #expect(store.entries == [first])
        #expect(await server.writes == 0)
        try await plan.confirm(history: store)
        let next = HistoryStore(root: root)
        #expect(next.entries.count == 2)
        let repeated = try await ManualTransfer.preview(.download, provider: provider, history: next)
        #expect(repeated.additions == 0)
        try await repeated.confirm(history: next)
        #expect(next.entries == store.entries)
        #expect(await server.writes == 0)
    }

    @Test func rejectsStaleConfirmationInEitherDirection() async throws {
        defer { cleanup() }
        let first = try row()
        let store = HistoryStore(root: root)
        let server = try ManualServer([first])
        let provider = try dav(server)
        let download = try await ManualTransfer.preview(.download, provider: provider, history: store)
        try await server.change([])
        do {
            try await download.confirm(history: store)
            Issue.record("Stale download succeeded")
        } catch { #expect(error as? ManualError == .conflict) }
        #expect(store.entries.isEmpty)
        try store.importManual([first], expected: [])
        let upload = try await ManualTransfer.preview(.upload, provider: provider, history: store)
        try store.importManual([row()], expected: [first])
        do {
            try await upload.confirm(history: store)
            Issue.record("Stale upload succeeded")
        } catch { #expect(error as? ManualError == .conflict) }
        #expect(await server.writes == 0)
    }

    @Test func cloudCacheAndPendingIDsStayIsolatedEvenWhenSignedOut() async throws {
        defer { cleanup() }
        let cached = try row()
        let pending = try row()
        let local = try row()
        try HistoryFolder(url: root.appending(path: "cache-A")).save(cached)
        try HistoryFolder(url: root.appending(path: "pending-B")).save(pending)
        try HistoryFolder(url: root.appending(path: "device")).save(local)
        let store = HistoryStore(root: root)
        let server = try ManualServer()
        let provider = try dav(server)
        let upload = try await ManualTransfer.preview(.upload, provider: provider, history: store)
        #expect(upload.localCount == 1)
        #expect(await server.writes == 0)
        try await upload.confirm(history: store)
        let snapshot = try await provider.read()
        let bytes = try #require(snapshot.data)
        let exported = try ManualBackup.decode(bytes)
        #expect(exported == [local])
        for protected in [cached, pending] {
            try await server.change([row(), protected])
            do {
                _ = try await ManualTransfer.preview(.download, provider: provider, history: store)
                Issue.record("Account row passed validation")
            } catch { #expect(error as? ManualError == .conflict) }
        }
        #expect(HistoryStore(root: root).entries == [local])
    }

    @Test func conflictAndWriteFailurePreserveEveryRow() throws {
        defer { cleanup() }
        let first = try row()
        let other = try row()
        let conflicting = try row(id: first.id, score: 9)
        try HistoryFolder(url: root.appending(path: "device")).save(first)
        let store = HistoryStore(root: root)
        #expect(throws: ManualError.conflict) {
            try store.importManual([other, conflicting], expected: [first])
        }
        // A file blocking the import directory cannot partially install a backup.
        try Data().write(to: root.appending(path: "manual"))
        #expect(throws: (any Error).self) {
            try store.importManual([other], expected: [first])
        }
        #expect(store.entries == [first])
        let saved = try HistoryFolder(url: root.appending(path: "device")).load()
        #expect(saved == [first])
    }

    @Test func cancelledReadDoesNotImportAndCancelledWriteIsNeverRetried() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let server = try ManualServer([row()])
        let provider = try dav(server)
        let download = try await ManualTransfer.preview(.download, provider: provider, history: store)
        await server.cancelNextReply()
        let read = Task { try await download.confirm(history: store) }
        do {
            try await read.value
            Issue.record("Cancelled import succeeded")
        } catch { #expect(error is CancellationError) }
        #expect(store.entries.isEmpty)
        #expect(HistoryStore(root: root).entries.isEmpty)
        try store.importManual([row()], expected: [])
        let upload = try await ManualTransfer.preview(.upload, provider: provider, history: store)
        await server.cancelNextReply()
        let write = Task { try await upload.confirm(history: store) }
        do {
            try await write.value
            Issue.record("Unverified write reported success")
        } catch { #expect(error as? ManualError == .uncertain) }
        #expect(await server.writes == 1)
        #expect(store.entries.count == 1)
    }

    @Test func authenticationChallengesNeverSupplyCredentials() {
        for method in [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodClientCertificate,
                       NSURLAuthenticationMethodDefault, NSURLAuthenticationMethodHTTPDigest] {
            let (action, credential) = ManualHTTPS.authentication(for: method)
            #expect(action == .cancelAuthenticationChallenge)
            #expect(credential == nil)
        }
        let (action, credential) = ManualHTTPS.authentication(for: NSURLAuthenticationMethodServerTrust)
        #expect(action == .performDefaultHandling)
        #expect(credential == nil)
    }

    @Test func transportIsEphemeralAndDeclinesRedirects() async throws {
        let configuration = ManualHTTPS.configuration()
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        let origin = try #require(URL(string: "https://example.invalid/"))
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: origin)  // Suspended. Never resume it.
        let response = try #require(HTTPURLResponse(url: origin, statusCode: 307, httpVersion: nil, headerFields: nil))
        for location in ["https://example.invalid/next", "http://example.invalid/", "https://other.invalid/"] {
            let url = try #require(URL(string: location))
            let result = await ManualHTTPS().urlSession(session, task: task, willPerformHTTPRedirection: response,
                                                        newRequest: URLRequest(url: url))
            #expect(result == nil)
        }
    }
}
