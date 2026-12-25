import Foundation

/// Metadata lookup only. A selected ID still requires a fresh authenticated preview.
struct GistSearch: Sendable {
    private struct User: Decodable { let id: Int64 }
    private struct Listing: Decodable {
        struct File: Decodable {
            let filename: String
            let truncated: Bool?
        }

        let id: String
        let owner: User
        let `public`: Bool
        let truncated: Bool?
        let files: [String: File]
    }

    let scope: ManualProvider.Scope
    let transport: any ManualTransport
    private static let pages = 1...10

    static func permitsPage(_ request: URLRequest) -> Bool {
        guard request.httpMethod == "GET", let url = request.url else { return false }
        return pages.contains { url.absoluteString == pageURL($0) }
    }

    private static func pageURL(_ page: Int) -> String {
        "https://api.github.com/gists?page=\(page)"
    }

    func candidates(token: String) async throws -> [String] {
        try await list(token: token, creating: false).ids
    }

    func ownerForCreation(token: String) async throws -> Int64 {
        guard scope == .apple else { throw ManualError.destination }
        let result = try await list(token: token, creating: true)
        guard result.ids.isEmpty else { throw ManualError.conflict }
        return result.owner
    }

    private func list(token: String, creating: Bool) async throws -> (owner: Int64, ids: [String]) {
        let authorization = try ManualProvider.githubAuthorization(token)
        func get(_ endpoint: String, limit: Int) async throws -> ManualResponse {
            try Task.checkCancellation()
            guard let url = URL(string: endpoint) else { throw ManualError.destination }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let response = try await transport.send(request, limit: limit)
            try Task.checkCancellation()
            guard response.status == 200, response.data.count <= limit,
                  let type = response.headers["content-type"]?.split(separator: ";").first,
                  type.trimmingCharacters(in: .whitespaces).lowercased() == "application/json"
            else { throw ManualError.invalid }
            return response
        }
        func user() async throws -> Int64 {
            let response = try await get("https://api.github.com/user", limit: 64_000)
            guard let id = try? JSONDecoder().decode(User.self, from: response.data).id, id > 0 else { throw ManualError.invalid }
            return id
        }

        let owner = try await user()
        var visited = Set<String>()
        var ids = [String]()
        var expectedLast: Int?
        for page in Self.pages {
            let response = try await get(Self.pageURL(page), limit: ManualBackup.limit)
            guard let rows = try? JSONDecoder().decode([Listing].self, from: response.data),
                  rows.count <= 30 else { throw ManualError.invalid }
            for row in rows {
                guard row.id.wholeMatch(of: /[A-Fa-f0-9]{5,64}/) != nil, row.owner.id == owner else { throw ManualError.invalid }
                guard visited.insert(row.id.lowercased()).inserted else { throw ManualError.conflict }
                if creating {
                    guard row.truncated != true, !row.files.isEmpty else { throw ManualError.invalid }
                    for (name, item) in row.files {
                        guard !name.isEmpty, name == item.filename, item.truncated != true else { throw ManualError.invalid }
                        if name.caseInsensitiveCompare(scope.filename) == .orderedSame {
                            throw ManualError.conflict
                        }
                    }
                }
                guard !row.public else { continue }
                guard row.truncated != true else { throw ManualError.invalid }
                guard row.files.count == 1, let file = row.files[scope.filename] else { continue }
                guard file.filename == scope.filename, file.truncated != true else { throw ManualError.invalid }
                ids.append(row.id)
            }
            // Never use a Link destination. Even on a short page, reject ambiguous pagination.
            let more = try Self.hasNext(response.headers["link"], page: page, last: &expectedLast)
            if !more && (rows.count < 30 || expectedLast == page) {
                guard try await user() == owner else { throw ManualError.conflict }
                return (owner, ids)
            }
        }
        throw ManualError.tooLarge
    }

    private static func hasNext(_ header: String?, page: Int, last: inout Int?) throws -> Bool {
        guard let header else {
            guard last == nil || last == page else { throw ManualError.invalid }
            return false
        }
        guard !header.isEmpty, header.utf8.count <= 2048 else { throw ManualError.invalid }
        var relations = Set<String>()
        for item in header.components(separatedBy: ",") {
            let value = item.trimmingCharacters(in: .whitespaces)
            guard let match = value.wholeMatch(of: #/<https:\/\/api\.github\.com\/gists\?page=([0-9]+)>;\s*rel="(next|last|first|prev)"/#),
                  let number = Int(match.1), number > 0,
                  relations.insert(String(match.2)).inserted,
                  match.2 != "first" || (number == 1 && page > 1),
                  match.2 != "prev" || number == page - 1,
                  match.2 != "next" || number == page + 1 else { throw ManualError.invalid }
            if match.2 == "last" {
                guard pages.contains(number), number >= page, last == nil || last == number
                else { throw ManualError.invalid }
                last = number
            }
        }
        if let last, (last > page) != relations.contains("next") { throw ManualError.invalid }
        return relations.contains("next")
    }
}
