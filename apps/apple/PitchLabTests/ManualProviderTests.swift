import Foundation
import Testing
@testable import PitchLab

struct ManualProviderTests {
    private actor Script: ManualTransport {
        private var responses: [ManualResponse]
        private(set) var requests: [URLRequest] = []

        init(_ responses: [ManualResponse]) { self.responses = responses }

        func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
            requests.append(request)
            guard !responses.isEmpty else { throw ManualError.network }
            let response = responses.removeFirst()
            guard response.data.count <= limit else { throw ManualError.tooLarge }
            return response
        }
    }

    private let gist = ManualProvider.Target.gist(id: "abcdef", token: "synthetic")
    private let folder = "https://dav.example.invalid:8443/history/"
    private let name = ManualBackup.filename
    private let owner = ManualResponse(status: 200, headers: [:], data: Data(#"{"id":42}"#.utf8))

    private func dav(_ endpoint: String? = nil) -> ManualProvider.Target {
        .webDAV(url: endpoint ?? folder, user: "demo", password: "synthetic")
    }

    private func response(_ code: Int, _ body: Data = Data(), headers: [String: String] = [:]) -> ManualResponse {
        ManualResponse(status: code, headers: headers, data: body)
    }

    private func backup() throws -> Data {
        let row = try #require(HistoryEntry(
            id: UUID(), completedAt: Date(timeIntervalSince1970: 1_800_000_000),
            mode: .practice, level: 100, correct: 6
        ))
        return try ManualBackup.encode([row])
    }

    private func gistResponse(
        _ data: Data, fields: [String: Any] = [:], fileFields: [String: Any] = [:], extra: Bool = false
    ) throws -> ManualResponse {
        var file: [String: Any] = [
            "filename": name, "truncated": false, "content": String(decoding: data, as: UTF8.self),
            "raw_url": "https://untrusted.example.invalid/file"
        ]
        file.merge(fileFields) { _, new in new }
        var files = [name: file]
        if extra { files["pitchlab.json"] = file }
        var body: [String: Any] = ["public": false, "id": "abcdef", "owner": ["id": 42], "files": files]
        body.merge(fields) { _, new in new }
        return response(200, try JSONSerialization.data(withJSONObject: body))
    }

    @Test func validatesDestinationsBeforeAnyRequest() throws {
        let script = Script([])
        for url in [String(folder.dropLast()), folder, folder + name] {
            let provider = try ManualProvider(target: dav(url), transport: script)
            #expect(provider.destination == folder + name)
        }
        for url in [
            "http://example.invalid/", "https:///folder", "https://demo:pass@example.invalid/",
            "https://127.1/", "https://2130706433/", "https://0x7f000001/", "https://0177.0.0.1/",
            "https://@example.invalid", "https://example.invalid:0/", "https://example.invalid:65536/",
            "https://example.invalid\\@other.invalid", "https://%65xample.invalid/",
            folder + "?secret", folder + "#", folder + "pitchlab.json", folder + "other.txt",
            folder + "sub/../", folder + "./", folder + "/sub/", folder + "sub%2Ffile",
            folder + "%252E%252E/", folder + "pitchlab%2Ejson", folder + name + "/"
        ] {
            #expect(throws: ManualError.destination) { try ManualProvider(target: dav(url), transport: script) }
        }
        for id in ["", "not-hex", "../abcde", "aabbcc?x", String(repeating: "a", count: 65)] {
            #expect(throws: ManualError.destination) {
                try ManualProvider(target: .gist(id: id, token: "synthetic"), transport: script)
            }
        }
        for target in [
            ManualProvider.Target.webDAV(url: folder, user: "demo:other", password: "synthetic"),
            .webDAV(url: folder, user: "demo", password: ""),
            .gist(id: "abcdef", token: "demo\r\nHost:other")
        ] {
            #expect(throws: ManualError.credentials) { try ManualProvider(target: target, transport: script) }
        }
    }

    @Test func gistRechecksOwnerAndContentThenPatchesAndReadsBack() async throws {
        let before = try gistResponse(ManualBackup.encode([]))
        let data = try backup()
        let after = try gistResponse(data)
        let script = Script([owner, before, owner, before, after, after])
        let provider = try ManualProvider(target: gist, transport: script)
        let preview = try await provider.read()
        try await provider.write(data, replacing: preview)
        let calls = await script.requests
        let user = "https://api.github.com/user"
        let url = "https://api.github.com/gists/abcdef"
        #expect(calls.map { $0.url?.absoluteString } == [user, url, user, url, url, url])
        #expect(calls.map(\.httpMethod) == ["GET", "GET", "GET", "GET", "PATCH", "GET"])
        #expect(calls.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic" })
        let body = try #require(calls.first { $0.httpMethod == "PATCH" }?.httpBody)
        let patch = try JSONDecoder().decode([String: [String: [String: String]]].self, from: body)
        #expect(patch == ["files": [name: ["content": String(decoding: data, as: UTF8.self)]]])
    }

    @Test func rejectsNonDedicatedGistsAndNeverFollowsMetadata() async throws {
        let data = try backup()
        for invalid in try [
            gistResponse(data, fields: ["public": true]),
            gistResponse(data, fields: ["truncated": true]),
            gistResponse(data, fields: ["owner": ["id": 99]]),
            gistResponse(data, fields: ["id": "12345"]),
            gistResponse(data, fileFields: ["truncated": true]),
            gistResponse(data, fileFields: ["filename": "pitchlab.json"]),
            gistResponse(data, fileFields: ["content": NSNull()]),
            gistResponse(data, extra: true),
            gistResponse(Data(#"{"syncVersion":1}"#.utf8))
        ] {
            let script = Script([owner, invalid])
            let provider = try ManualProvider(target: gist, transport: script)
            await #expect(throws: ManualError.invalid) { try await provider.read() }
            #expect(await script.requests.count == 2)
        }
        let missing = try ManualProvider(target: gist, transport: Script([owner, response(404)]))
        await #expect(throws: ManualError.missing) { try await missing.read() }
    }

    @Test func gistStalePreviewNeverWritesAndFailedVerificationNeverRetries() async throws {
        let before = try ManualBackup.encode([])
        let data = try backup()
        let preview = ManualSnapshot(data: before, etag: nil)
        let old = try gistResponse(before)
        let new = try gistResponse(data)
        let stale = Script([owner, new])
        let provider = try ManualProvider(target: gist, transport: stale)
        await #expect(throws: ManualError.conflict) { try await provider.write(data, replacing: preview) }
        #expect(await stale.requests.map(\.httpMethod) == ["GET", "GET"])
        for replies in [[owner, old], [owner, old, old], [owner, old, new, old],
                        [owner, old, try gistResponse(data, fields: ["public": true])]] {
            let script = Script(replies)
            let writer = try ManualProvider(target: gist, transport: script)
            await #expect(throws: ManualError.uncertain) { try await writer.write(data, replacing: preview) }
            #expect(await script.requests.filter { $0.httpMethod == "PATCH" }.count == 1)
        }
    }

    @Test func davUsesExactlyOneConditionalHeaderAndVerifiesBytes() async throws {
        let data = try backup()
        for create in [true, false] {
            let initial = create ? response(404) : response(200, try ManualBackup.encode([]), headers: ["etag": #""v1""#])
            let script = Script([initial, response(create ? 201 : 204), response(200, data)])
            let provider = try ManualProvider(target: dav(), transport: script)
            let preview = try await provider.read()
            try await provider.write(data, replacing: preview)
            let calls = await script.requests
            #expect(calls.map(\.httpMethod) == ["GET", "PUT", "GET"])
            #expect(calls.allSatisfy { $0.url?.absoluteString == folder + name })
            let put = try #require(calls.first { $0.httpMethod == "PUT" })
            #expect(put.httpBody == data)
            let basic = Data("demo:synthetic".utf8).base64EncodedString()
            #expect(put.value(forHTTPHeaderField: "Authorization") == "Basic " + basic)
            #expect(put.value(forHTTPHeaderField: "If-None-Match") == (create ? "*" : nil))
            #expect(put.value(forHTTPHeaderField: "If-Match") == (create ? nil : #""v1""#))
        }
    }

    @Test func davRejectsWeakTagsStaleWritesAndDestructiveChanges() async throws {
        let data = try backup()
        let script = Script([response(412)])
        let provider = try ManualProvider(target: dav(), transport: script)
        for tag in [nil, "weak", #"W/"abc""#, "*", #""a","b""#, "\"a\r\nb\""] {
            let preview = ManualSnapshot(data: data, etag: tag)
            await #expect(throws: ManualError.etag) { try await provider.write(data, replacing: preview) }
        }
        let preview = ManualSnapshot(data: data, etag: #""original""#)
        await #expect(throws: ManualError.conflict) {
            try await provider.write(ManualBackup.encode([]), replacing: preview)
        }
        await #expect(throws: ManualError.invalid) {
            try await provider.write(Data("{}".utf8), replacing: preview)
        }
        #expect(await script.requests.isEmpty)
        await #expect(throws: ManualError.conflict) { try await provider.write(data, replacing: preview) }
        #expect(await script.requests.map(\.httpMethod) == ["PUT"])
    }

    @Test func rejectsUnexpectedReadsAndReportsUnverifiedWrites() async throws {
        let html = Data("<html>sign in</html>".utf8)
        let data = try backup()
        for (reply, error) in [
            (response(401), ManualError.credentials), (response(302), .redirect),
            (response(404, Data(#"{"syncVersion":1,"schemaVersion":1,"sessions":[],"settings":{}}"#.utf8)), .invalid),
            (response(404, Data(#"{"syncVersion":2,"schemaVersion":2,"sessions":[],"settings":{}}"#.utf8)), .invalid),
            (response(404, Data(#"{"error":"login"}"#.utf8)), .invalid),
            (response(404, html), .invalid), (response(404, Data([0xef, 0xbb, 0xbf]) + html), .invalid),
            (response(404, headers: ["content-type": "text/html"]), .invalid), (response(200, Data("{}".utf8)), .invalid),
            (response(200, data, headers: ["content-type": "text/html"]), .invalid),
            (response(206, data), .invalid), (response(200, Data(count: ManualBackup.limit + 1)), .tooLarge)
        ] {
            let script = Script([reply])
            let provider = try ManualProvider(target: dav(), transport: script)
            await #expect(throws: error) { try await provider.read() }
            #expect(await script.requests.map(\.httpMethod) == ["GET"])
        }
        let preview = ManualSnapshot(data: nil, etag: nil)
        for replies in [[response(500)], [response(202)], [response(204), response(404)],
                        [response(200, html)], [response(204), response(200, try ManualBackup.encode([]))]] {
            let script = Script(replies)
            let provider = try ManualProvider(target: dav(), transport: script)
            await #expect(throws: ManualError.uncertain) { try await provider.write(data, replacing: preview) }
            #expect(await script.requests.filter { $0.httpMethod == "PUT" }.count == 1)
        }
    }
}
