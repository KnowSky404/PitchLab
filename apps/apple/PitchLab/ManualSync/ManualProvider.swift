import Foundation

struct ManualSnapshot: Sendable {
    let data: Data?
    let etag: String?
}

struct ManualProvider: Sendable {
    enum Target: Sendable {
        case gist(id: String, token: String)
        case webDAV(url: String, user: String, password: String)
    }

    enum Scope: Sendable {
        case apple, exchange

        var filename: String { self == .apple ? ManualBackup.filename : DirectionExchange.filename }

        func decode(_ data: Data) throws -> [ExchangeRow] {
            switch self {
            case .apple: try ManualBackup.decode(data).map(ExchangeRow.init(apple:))
            case .exchange: try DirectionExchange.decode(data)
            }
        }

        func encode(_ rows: [ExchangeRow]) throws -> Data {
            switch self {
            case .apple: try ManualBackup.encode(rows.map { try $0.appleEntry() })
            case .exchange: try DirectionExchange.encode(rows)
            }
        }
    }

    let scope: Scope
    private let endpoint: URL
    private let gistID: String?
    private let authorization: String
    private let transport: any ManualTransport

    var destination: String { endpoint.absoluteString }

    init(target: Target, transport: any ManualTransport, scope: Scope = .apple) throws {
        self.scope = scope
        self.transport = transport
        switch target {
        case let .gist(id, token):
            guard id.wholeMatch(of: /[A-Fa-f0-9]{5,64}/) != nil,
                  let url = URL(string: "https://api.github.com/gists/\(id)")
            else { throw ManualError.destination }
            endpoint = url
            gistID = id
            authorization = try Self.githubAuthorization(token)
        case let .webDAV(url, user, password):
            endpoint = try Self.webDAVEndpoint(url, filename: scope.filename)
            guard !user.isEmpty, !password.isEmpty, !user.contains(":"),
                  (user + password).rangeOfCharacter(from: .controlCharacters) == nil
            else { throw ManualError.credentials }
            gistID = nil
            authorization = "Basic " + Data("\(user):\(password)".utf8).base64EncodedString()
        }
    }

    static func githubAuthorization(_ token: String) throws -> String {
        guard !token.isEmpty, token.utf8.allSatisfy({ (33...126).contains($0) })
        else { throw ManualError.credentials }
        return "Bearer " + token
    }

    private static func validHost(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard let suffix = labels.last, host.utf8.count <= 253 else { return false }
        // A numeric host must be a canonical dotted quad, never a shortened,
        // octal, hexadecimal or single-integer address.
        if suffix.wholeMatch(of: /[0-9]+|0[xX][0-9a-fA-F]+/) != nil {
            return labels.count == 4 && labels.allSatisfy { label in
                guard let octet = UInt8(label) else { return false }
                return String(octet) == label
            }
        }
        return labels.allSatisfy {
            $0.wholeMatch(of: /[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?/) != nil
        }
    }

    private static func webDAVEndpoint(_ input: String, filename: String) throws -> URL {
        // Validate the literal authority and path before URL normalization. No
        // percent decoding, dot segments, user info or alternate file names.
        guard input.hasPrefix("https://"), !input.contains("%"),
              var parts = URLComponents(string: input, encodingInvalidCharacters: false),
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              let host = parts.host, validHost(host),
              (1...65535).contains(parts.port ?? 443),
              input == "https://" + host + (parts.port.map { ":\($0)" } ?? "") + parts.path,
              parts.path.wholeMatch(of: #/[A-Za-z0-9._~/-]*/#) != nil, !parts.path.contains("//")
        else { throw ManualError.destination }
        let segments = parts.path.split(separator: "/")
        let isFile = parts.path.hasSuffix("/" + filename)
        let folders = segments.dropLast(isFile ? 1 : 0)
        guard folders.allSatisfy({ !$0.hasSuffix(".") && !$0.lowercased().hasSuffix(".json") }),
              isFile || parts.path.hasSuffix("/") || segments.last?.contains(".") != true
        else { throw ManualError.destination }
        if !isFile {
            if !parts.path.hasSuffix("/") { parts.path += "/" }
            parts.path += filename
        }
        guard let url = parts.url else { throw ManualError.destination }
        return url
    }

    func read() async throws -> ManualSnapshot {
        if let gistID {
            let owner = try await githubUser()
            let data = try await readGist(gistID, owner: owner)
            return ManualSnapshot(data: data, etag: nil)
        }
        let response = try await send(request("GET"), limit: ManualBackup.limit)
        if response.status == 404 {
            // Strict creation mode: no login page or ambiguous error document.
            guard response.data.isEmpty else { throw ManualError.invalid }
            return ManualSnapshot(data: nil, etag: nil)
        }
        guard response.status == 200 else { throw ManualError.invalid }
        _ = try scope.decode(response.data)
        return ManualSnapshot(data: response.data, etag: response.headers["etag"])
    }

    func write(_ data: Data, replacing snapshot: ManualSnapshot) async throws {
        let entries = try scope.decode(data)
        if let original = snapshot.data {
            // The codec has already rejected duplicate identifiers.
            let retained = Dictionary(uniqueKeysWithValues: entries.map { ($0.id, $0) })
            let previous = try scope.decode(original)
            guard previous.allSatisfy({ retained[$0.id] == $0 }) else { throw ManualError.conflict }
        }

        var update = request(gistID == nil ? "PUT" : "PATCH")
        update.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let owner: Int64?
        if let gistID {
            guard let original = snapshot.data else { throw ManualError.missing }
            let user = try await githubUser()
            // Gist PATCH is not atomic. Narrow the race and never retry a write.
            guard try await readGist(gistID, owner: user) == original else { throw ManualError.conflict }
            owner = user
            let files = [scope.filename: ["content": String(decoding: data, as: UTF8.self)]]
            update.httpBody = try JSONEncoder().encode(["files": files])
        } else {
            owner = nil
            if snapshot.data == nil {
                update.setValue("*", forHTTPHeaderField: "If-None-Match")
            } else {
                guard let tag = snapshot.etag, tag.wholeMatch(of: /"[!#-~]+"/) != nil
                else { throw ManualError.etag }
                update.setValue(tag, forHTTPHeaderField: "If-Match")
            }
            update.httpBody = data
        }

        let response = try await send(update, limit: gistID == nil ? ManualBackup.limit : Self.gistLimit)
        // From this point the server may already have saved the data. Any
        // missing or contradictory evidence requires a fresh manual inspection.
        do {
            if let gistID, let owner {
                guard try gistContent(response, id: gistID, owner: owner) == data,
                      try await readGist(gistID, owner: owner) == data else { throw ManualError.uncertain }
            } else {
                guard [200, 201, 204].contains(response.status),
                      response.data.isEmpty || (response.status != 204 && response.data == data),
                      try await read().data == data else { throw ManualError.uncertain }
            }
        } catch { throw ManualError.uncertain }
    }

    private struct User: Decodable { let id: Int64 }
    private struct Gist: Decodable {
        struct File: Decodable {
            let filename: String
            let truncated: Bool
            let content: String
        }

        let id: String
        let owner: User
        let `public`: Bool
        let truncated: Bool?
        let files: [String: File]
    }

    // JSON escaping and GitHub metadata are outside the backup's own byte limit.
    private static let gistLimit = ManualBackup.limit * 3

    private func githubUser() async throws -> Int64 {
        guard let url = URL(string: "https://api.github.com/user") else { throw ManualError.destination }
        let response = try await send(request("GET", at: url), limit: 64_000)
        guard response.status == 200, let user = try? JSONDecoder().decode(User.self, from: response.data),
              user.id > 0 else { throw ManualError.invalid }
        return user.id
    }

    private func readGist(_ id: String, owner: Int64) async throws -> Data {
        let response = try await send(request("GET"), limit: Self.gistLimit)
        return try gistContent(response, id: id, owner: owner)
    }

    private func gistContent(_ response: ManualResponse, id: String, owner: Int64) throws -> Data {
        guard response.status == 200, let gist = try? JSONDecoder().decode(Gist.self, from: response.data),
              gist.id == id, gist.owner.id == owner, !gist.public, gist.truncated != true,
              gist.files.count == 1, let file = gist.files[scope.filename],
              file.filename == scope.filename, !file.truncated else { throw ManualError.invalid }
        let data = Data(file.content.utf8)
        _ = try scope.decode(data)
        return data
    }

    private func request(_ method: String, at url: URL? = nil) -> URLRequest {
        var request = URLRequest(url: url ?? endpoint)
        request.httpMethod = method
        request.setValue(authorization, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest, limit: Int) async throws -> ManualResponse {
        try Task.checkCancellation()
        let writing = request.httpMethod != "GET"
        let response: ManualResponse
        do {
            response = try await transport.send(request, limit: limit)
            try Task.checkCancellation()
        } catch {
            if writing { throw ManualError.uncertain }
            throw error
        }
        switch response.status {
        case 401, 403: throw ManualError.credentials
        case 404 where !writing && gistID == nil: break
        case 404: throw ManualError.missing
        case 409, 412: throw ManualError.conflict
        case 413: throw ManualError.tooLarge
        case 400, 405, 415, 422: throw ManualError.invalid
        case 300...399: throw writing ? ManualError.uncertain : ManualError.redirect
        case 200...299: break
        default: throw writing ? ManualError.uncertain : ManualError.network
        }
        guard response.data.count <= limit else { throw writing ? ManualError.uncertain : ManualError.tooLarge }
        let type = response.headers["content-type"]?.lowercased() ?? ""
        guard !type.contains("html") else { throw writing ? ManualError.uncertain : ManualError.invalid }
        return response
    }
}

private extension ManualResponse {
    var isJSON: Bool {
        guard let mime = headers["content-type"]?.split(separator: ";").first else { return false }
        return mime.trimmingCharacters(in: .whitespaces).lowercased() == "application/json"
    }
}

/// One explicit proposal, never reused for a retry. Confined to the existing
/// Apple summary backup. Direction exchange continues to require an existing ID.
@MainActor
final class GistCreationReview {
    let owner: Int64
    private let data: Data
    private let transport: any ManualTransport
    private var token: String?
    let count: Int

    private init(owner: Int64, data: Data, count: Int, transport: any ManualTransport, token: String) {
        self.owner = owner
        self.data = data
        self.count = count
        self.transport = transport
        self.token = token
    }

    static func preview(history: HistoryStore, token: String, transport: any ManualTransport) async throws -> GistCreationReview {
        let rows = try history.manualRows()
        guard !rows.isEmpty else { throw ManualError.missing }
        let snapshot = try ManualBackup.encode(rows)
        let search = GistSearch(scope: .apple, transport: transport)
        let owner = try await search.ownerForCreation(token: token)
        try Task.checkCancellation()
        guard try history.manualRows() == rows else { throw ManualError.conflict }
        return GistCreationReview(owner: owner, data: snapshot, count: rows.count, transport: transport, token: token)
    }

    func confirm(history: HistoryStore) async throws -> String {
        guard let token else { throw ManualError.conflict }
        self.token = nil
        try Task.checkCancellation()
        let search = GistSearch(scope: .apple, transport: transport)
        guard try await search.ownerForCreation(token: token) == owner,
              try ManualBackup.encode(history.manualRows()) == data else { throw ManualError.conflict }
        // No suspension between the final device snapshot check and issuing the request.
        return try await ManualProvider.createAppleGist(token: token, owner: owner, data: data, transport: transport)
    }
}

extension ManualProvider {
    private struct NewBackup: Encodable {
        let description = "PitchLab Apple history"
        let `public` = false
        let files: [String: [String: String]]
    }

    @MainActor
    fileprivate static func createAppleGist(token: String, owner: Int64, data: Data, transport: any ManualTransport) async throws -> String {
        guard let url = URL(string: "https://api.github.com/gists") else { throw ManualError.destination }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(try githubAuthorization(token), forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let content = String(decoding: data, as: UTF8.self)
        request.httpBody = try JSONEncoder().encode(NewBackup(files: [ManualBackup.filename: ["content": content]]))
        try Task.checkCancellation()
        do {
            let response = try await transport.send(request, limit: gistLimit)
            try Task.checkCancellation()
            guard response.status == 201, response.data.count <= gistLimit, response.isJSON,
                  let gist = try? JSONDecoder().decode(Gist.self, from: response.data),
                  gist.owner.id == owner, !gist.public, gist.truncated != true,
                  gist.files.count == 1, let file = gist.files[ManualBackup.filename],
                  file.filename == ManualBackup.filename, !file.truncated,
                  Data(file.content.utf8) == data else { throw ManualError.uncertain }
            let created = try ManualProvider(target: .gist(id: gist.id, token: token), transport: transport)
            guard try await created.githubUser() == owner else { throw ManualError.uncertain }
            let readback = try await created.send(created.request("GET"), limit: gistLimit)
            guard readback.isJSON, try created.gistContent(readback, id: gist.id, owner: owner) == data
            else { throw ManualError.uncertain }
            return gist.id
        } catch {
            // No blind repeat after an ambiguous write, redirect, cancellation or readback failure.
            throw ManualError.uncertain
        }
    }
}
