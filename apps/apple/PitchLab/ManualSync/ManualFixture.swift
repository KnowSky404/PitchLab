#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Only reachable in a simulator with both an isolated UI-test history and
/// an explicit synthetic transport request. Never opens a real connection.
actor ManualFixture: ManualTransport {
    private var dav: Data?

    func send(_ request: URLRequest, limit: Int) async throws -> ManualResponse {
        let headers = ["content-type": "application/json", "etag": "\"fixture\""]
        guard let url = request.url else { throw ManualError.destination }
        if url.host == "api.github.com", request.httpMethod == "GET" {
            if url.path == "/user" {
                return ManualResponse(status: 200, headers: headers, data: Data(#"{"id":42}"#.utf8))
            }
            guard url.path == "/gists/abcde",
                  let row = HistoryEntry(id: UUID(uuidString: "692B5A66-BA12-4114-8104-06F928304EA9")!,
                                         completedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                         mode: .practice, level: 700, correct: 8)
            else { throw ManualError.invalid }
            let content = String(decoding: try ManualBackup.encode([row]), as: UTF8.self)
            let name = ManualBackup.filename
            let data = try JSONSerialization.data(withJSONObject: [
                "id": "abcde", "owner": ["id": 42], "public": false,
                "files": [name: ["filename": name, "truncated": false, "content": content]]
            ])
            return ManualResponse(status: 200, headers: headers, data: data)
        }
        guard url.absoluteString == "https://example.invalid/dav/" + ManualBackup.filename
        else { throw ManualError.destination }
        if request.httpMethod == "PUT" {
            guard dav == nil, request.value(forHTTPHeaderField: "If-None-Match") == "*"
            else { throw ManualError.conflict }
            dav = request.httpBody
            return ManualResponse(status: 201, headers: headers, data: Data())
        }
        return ManualResponse(status: dav == nil ? 404 : 200, headers: headers, data: dav ?? Data())
    }
}
#endif
