#if DEBUG && targetEnvironment(simulator)
import Foundation

/// Only reachable in a simulator with both an isolated UI-test history and
/// an explicit synthetic transport request. Never opens a real connection.
actor ManualFixture: ManualTransport {
    private var dav: Data?
    private var shared: Data?
    private let freshAccount = ProcessInfo.processInfo.environment["PITCHLAB_EMPTY_GIST_FIXTURE"] == "1"
    private var created: String?

    func send(_ request: URLRequest, limit: Int) async throws -> ManualResponse {
        let headers = ["content-type": "application/json", "etag": "\"fixture\""]
        guard let url = request.url else { throw ManualError.destination }
        if freshAccount, url.host == "api.github.com", url.path == "/gists",
           request.httpMethod == "POST", created == nil {
            guard let body = request.httpBody,
                  let object = try JSONSerialization.jsonObject(with: body) as? [String: Any],
                  object["public"] as? Bool == false,
                  let files = object["files"] as? [String: [String: String]], files.count == 1,
                  let text = files[ManualBackup.filename]?["content"],
                  try ManualBackup.decode(Data(text.utf8)).count == 1 else { throw ManualError.invalid }
            created = text
            return try gist("bb123", file: ManualBackup.filename, content: text, headers: headers, status: 201)
        }
        if freshAccount, request.httpMethod == "GET", url.host == "api.github.com" {
            if url.path == "/gists", url.query == "page=1" {
                let item: [String: Any] = ["id": "bb123", "owner": ["id": 42], "public": false,
                                            "files": [ManualBackup.filename: ["filename": ManualBackup.filename]]]
                let body = try JSONSerialization.data(withJSONObject: created == nil ? [] : [item])
                return ManualResponse(status: 200, headers: headers, data: body)
            }
            if url.path == "/gists/bb123", let created {
                return try gist("bb123", file: ManualBackup.filename, content: created, headers: headers)
            }
        }
        if url.host == "api.github.com", request.httpMethod == "GET" {
            if url.path == "/gists", url.query == "page=1" {
                let items = [("abcde", ManualBackup.filename), ("12345", ManualBackup.filename),
                             ("fedcb", DirectionExchange.filename)].map { id, name -> [String: Any] in
                    ["id": id, "owner": ["id": 42], "public": false, "files": [name: ["filename": name]]]
                }
                return ManualResponse(status: 200, headers: headers, data: try JSONSerialization.data(withJSONObject: items))
            }
            if url.path == "/user" {
                return ManualResponse(status: 200, headers: headers, data: Data(#"{"id":42}"#.utf8))
            }
            if url.path == "/gists/fedcb", let sample = ProcessInfo.processInfo.environment["PITCHLAB_EXCHANGE_SAMPLE"] {
                return try gist("fedcb", file: DirectionExchange.filename, content: sample, headers: headers)
            }
            guard ["/gists/abcde", "/gists/12345"].contains(url.path),
                  let row = HistoryEntry(id: UUID(uuidString: "692B5A66-BA12-4114-8104-06F928304EA9")!,
                                         completedAt: Date(timeIntervalSince1970: 1_800_000_000),
                                         mode: .practice, level: 700, correct: 8)
            else { throw ManualError.invalid }
            let content = String(decoding: try ManualBackup.encode([row]), as: UTF8.self)
            return try gist(url.lastPathComponent, file: ManualBackup.filename, content: content, headers: headers)
        }
        let folder = "https://example.invalid/dav/"
        let exchange = url.absoluteString == folder + DirectionExchange.filename
        guard exchange || url.absoluteString == folder + ManualBackup.filename else { throw ManualError.destination }
        let current = exchange ? shared : dav
        if request.httpMethod == "PUT" {
            guard current == nil, request.value(forHTTPHeaderField: "If-None-Match") == "*"
            else { throw ManualError.conflict }
            if exchange { shared = request.httpBody } else { dav = request.httpBody }
            return ManualResponse(status: 201, headers: headers, data: Data())
        }
        return ManualResponse(status: current == nil ? 404 : 200, headers: headers, data: current ?? Data())
    }

    private func gist(_ id: String, file: String, content: String, headers: [String: String], status: Int = 200) throws -> ManualResponse {
        let data = try JSONSerialization.data(withJSONObject: [
            "id": id, "owner": ["id": 42], "public": false,
            "files": [file: ["filename": file, "truncated": false, "content": content]]
        ])
        return ManualResponse(status: status, headers: headers, data: data)
    }
}
#endif
