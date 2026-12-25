import Foundation
import Testing
@testable import PitchLab

private actor GistCreationScript: ManualTransport {
    enum Scenario: CaseIterable {
        case success, publicCopy, mixedCopy, clippedListing, blankName, lateArrival, changedOwner, wrongOwner,
             publicResponse, truncated, html, oversized, invalidID, lostReply, differentReadback, cancelWrite, extraFile, switchedAfterWrite
    }

    private let scenario: Scenario
    private(set) var writes = 0
    private(set) var paths = [String]()
    private(set) var uploaded: Data?
    private var searches = 0

    init(_ scenario: Scenario) { self.scenario = scenario }

    func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
        guard let url = request.url, let method = request.httpMethod,
              url.absoluteString.hasPrefix("https://api.github.com/"),
              request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic"
        else { throw ManualError.destination }
        paths.append(method + " " + url.path)
        let headers = ["content-type": "application/json"]
        func response(_ json: Any, status: Int = 200) throws -> ManualResponse {
            ManualResponse(status: status, headers: headers, data: try JSONSerialization.data(withJSONObject: json))
        }
        let name = ManualBackup.filename
        switch (method, url.path) {
        case ("GET", "/user"):
            let changed = scenario == .changedOwner && searches >= 2 || scenario == .switchedAfterWrite && writes > 0
            return try response(["id": changed ? 99 : 42])
        case ("GET", "/gists"):
            guard url.query == "page=1" else { throw ManualError.invalid }
            searches += 1
            if scenario == .clippedListing || scenario == .blankName {
                let key = scenario == .blankName ? "" : "other"
                let entry: [String: Any] = ["filename":key, "truncated":scenario == .clippedListing]
                let listing: [String: Any] = ["id":"faade", "owner":["id":42], "public":false, "files":[key:entry]]
                return try response([listing])
            }
            if scenario == .publicCopy || scenario == .mixedCopy || (scenario == .lateArrival && searches == 2) {
                var files = [name: ["filename": name]]
                if scenario == .mixedCopy { files["other"] = ["filename": "other"] }
                let item: [String: Any] = ["id":"faade", "owner":["id":42], "public":scenario == .publicCopy, "files":files]
                return try response([item])
            }
            return try response([])
        case ("POST", "/gists"):
            writes += 1
            guard url.query == nil, searches == 2, let body = request.httpBody,
                  let payload = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                  payload["public"] as? Bool == false,
                  let files = payload["files"] as? [String: [String: String]], files.count == 1,
                  let content = files[name]?["content"]
            else { throw ManualError.invalid }
            uploaded = Data(content.utf8)
            if scenario == .lostReply { throw ManualError.network }
            if scenario == .cancelWrite { withUnsafeCurrentTask { $0?.cancel() } }
            if scenario == .html { return ManualResponse(status: 201, headers: ["content-type":"text/html"], data: body) }
            if scenario == .oversized { return ManualResponse(status: 201, headers: headers, data: Data(count: limit + 1)) }
        case ("GET", "/gists/badde"):
            break
        default:
            throw ManualError.destination
        }
        guard let uploaded else { throw ManualError.missing }
        let different = method == "GET" && scenario == .differentReadback
        let text = different ? "{}" : String(decoding: uploaded, as: UTF8.self)
        let file: [String: Any] = ["filename": name, "content": text, "truncated": scenario == .truncated]
        var responseFiles = [name: file]
        if scenario == .extraFile { responseFiles["extra"] = file }
        let object: [String: Any] = ["id": scenario == .invalidID ? "../path" : "badde",
                                     "owner": ["id":scenario == .wrongOwner ? 9 : 42],
                                     "public":scenario == .publicResponse, "files":responseFiles]
        return try response(object, status: method == "POST" ? 201 : 200)
    }
}

@MainActor
struct GistCreationTests {
    private let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private func cleanup() { try? FileManager.default.removeItem(at: root) }
    private func row() throws -> HistoryEntry {
        try #require(HistoryEntry(id: UUID(), completedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                  mode: .practice, level: 700, correct: 5))
    }

    @Test func requiresUnchangedNonemptyLocalSourceAndNeverWritesDuringPreview() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let script = GistCreationScript(.success)
        await #expect(throws: ManualError.missing) {
            try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
        }
        #expect(await script.paths.isEmpty)
        let original = try row()
        try store.importManual([original], expected: [])
        let plan = try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
        #expect(await script.writes == 0)
        try store.importManual([row()], expected: [original])
        await #expect(throws: ManualError.conflict) { try await plan.confirm(history: store) }
        #expect(await script.writes == 0)
    }

    @Test func verifyPrivateCreationAndReadback() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let original = try row()
        try store.importManual([original], expected: [])
        let script = GistCreationScript(.success)
        let plan = try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
        #expect(plan.count == 1 && plan.owner == 42)
        let id = try await plan.confirm(history: store)
        #expect(id == "badde")
        await #expect(throws: ManualError.conflict) { try await plan.confirm(history: store) }
        #expect(await script.paths == ["GET /user", "GET /gists", "GET /user",
                                       "GET /user", "GET /gists", "GET /user", "POST /gists",
                                       "GET /user", "GET /gists/badde"])
        let posted = await script.uploaded
        #expect(try posted == ManualBackup.encode([original]))
        #expect(try store.manualRows() == [original])
    }

    @Test func duplicateOwnershipOrAmbiguousResponseNeverRetries() async throws {
        defer { cleanup() }
        let store = HistoryStore(root: root)
        let original = try row()
        try store.importManual([original], expected: [])
        for scenario in GistCreationScript.Scenario.allCases where scenario != .success {
            let script = GistCreationScript(scenario)
            if scenario == .clippedListing || scenario == .blankName {
                await #expect(throws: ManualError.invalid) {
                    try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
                }
                #expect(await script.writes == 0)
                continue
            }
            if scenario == .publicCopy || scenario == .mixedCopy {
                await #expect(throws: ManualError.conflict) {
                    try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
                }
                #expect(await script.writes == 0)
                continue
            }
            let plan = try await GistCreationReview.preview(history: store, token: "synthetic", transport: script)
            let beforeSend = scenario == .changedOwner || scenario == .lateArrival
            let result = await Task { @MainActor in try await plan.confirm(history: store) }.result
            guard case .failure(let failure) = result else {
                Issue.record("Unexpected success")
                continue
            }
            #expect(failure as? ManualError == (beforeSend ? .conflict : .uncertain))
            await #expect(throws: ManualError.conflict) { try await plan.confirm(history: store) }
            #expect(await script.writes == (beforeSend ? 0 : 1))
            #expect(try store.manualRows() == [original])
        }
    }
}
