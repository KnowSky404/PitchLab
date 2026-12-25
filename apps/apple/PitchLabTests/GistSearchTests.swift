import Foundation
import Testing
@testable import PitchLab

struct GistSearchTests {
    private actor Script: ManualTransport {
        private var replies: [ManualResponse]
        private(set) var urls = [String]()
        init(_ replies: [ManualResponse]) { self.replies = replies }

        func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
            guard let url = request.url, request.httpMethod == "GET",
                  request.httpBody == nil, request.value(forHTTPHeaderField: "Authorization") == "Bearer synthetic",
                  limit <= ManualBackup.limit else { throw ManualError.destination }
            urls.append(url.absoluteString)
            guard !replies.isEmpty else { throw ManualError.network }
            return replies.removeFirst()
        }
    }

    private func reply(_ json: String, status: Int = 200, link: String? = nil,
                       type: String = "application/json; charset=utf-8") -> ManualResponse {
        var headers = ["content-type": type]
        headers["link"] = link
        return ManualResponse(status: status, headers: headers, data: Data(json.utf8))
    }
    private var user: ManualResponse { reply(#"{"id":42}"#) }
    private func item(_ id: String, name: String = ManualBackup.filename, extra: String = "") -> String {
        #"{"id":"\#(id)","owner":{"id":42},"public":false,"files":{"\#(name)":{"filename":"\#(name)"}\#(extra)}}"#
    }

    @Test func showsOnlyMatchingIDsAndRechecksAccountWithoutFetchingFiles() async throws {
        let page = [item("aaaaa"), item("bbbbb", name: DirectionExchange.filename),
                    item("ccccc", name: "pitchlab.json"), item("ddddd", extra: #","note":{"filename":"note"}"#),
                    item("eeeee").replacingOccurrences(of: "false", with: "true")]
        let first = reply("[" + page.joined(separator: ",") + "]",
                          link: #"<https://api.github.com/gists?page=2>; rel="next""#)
        let second = reply("[\(item("fffff"))]", link: #"<https://api.github.com/gists?page=1>; rel="prev""#)
        for scope in [ManualProvider.Scope.apple, .exchange] {
            let script = Script([user, first, second, user])
            let found = try await GistSearch(scope: scope, transport: script).candidates(token: "synthetic")
            #expect(found == (scope == .apple ? ["aaaaa", "fffff"] : ["bbbbb"]))
            let origin = "https://api.github.com"
            #expect(await script.urls == [origin+"/user", origin+"/gists?page=1", origin+"/gists?page=2", origin+"/user"])
        }
    }

    @Test func emptyAndFailedLookupsRemainDistinct() async throws {
        let script = Script([user, reply("[]"), user])
        let ids = try await GistSearch(scope: .exchange, transport: script).candidates(token: "synthetic")
        #expect(ids.isEmpty)
        let row = item("abcde")
        for response in [
            reply("[]", status: 401), reply("[]", status: 302), reply("[]", status: 429),
            reply("[]", type: "text/html"), reply("oops"),
            reply("[\(item("../path"))]"), reply("[\(row)]".replacingOccurrences(of: "42", with: "44")),
            reply("[\(row)]".replacingOccurrences(of: "\"files\"", with: "\"truncated\":true,\"files\"")),
            reply("[]", link: #"<https://other.invalid/gists?page=2>; rel="next""#),
            reply("[]", link: #"<https://api.github.com/gists?page=3>; rel="next""#),
            reply(String(repeating: " ", count: ManualBackup.limit) + "[]")
        ] {
            let source = Script([user, response, user])
            await #expect(throws: ManualError.invalid) {
                try await GistSearch(scope: .apple, transport: source).candidates(token: "synthetic")
            }
            #expect(await source.urls.count == 2)
        }
    }

    @Test func rejectsChangedAccountAndRepeatedPages() async throws {
        let page = reply("[" + (0..<30).map { item(String(10000 + $0)) }.joined(separator: ",") + "]")
        for replies in [[user, page, page], [user, reply("[\(item("abcde")),\(item("ABCDE"))]")], [user, reply("[]"), reply(#"{"id":13}"#)]] {
            let source = Script(replies)
            await #expect(throws: ManualError.conflict) {
                try await GistSearch(scope: .apple, transport: source).candidates(token: "synthetic")
            }
        }
    }

    @Test func rejectsPrematureEndAndContradictoryPagination() async throws {
        let initial = reply("[\(item("abcde"))]", link: #"<https://api.github.com/gists?page=2>; rel="next", <https://api.github.com/gists?page=3>; rel="last""#)
        for response in [
            reply("[]"), reply("[]", link: #"<https://api.github.com/gists?page=9>; rel="prev""#),
            reply("[]", link: #"<https://api.github.com/gists?page=2>; rel="first""#),
            reply("[]", link: #"<https://api.github.com/gists?page=2>; rel="last""#)
        ] {
            let source = Script([user, initial, response, user])
            await #expect(throws: ManualError.invalid) {
                try await GistSearch(scope: .apple, transport: source).candidates(token: "synthetic")
            }
            #expect(await source.urls.count == 3)
        }
    }

    @Test func stopsAtPageBudgetAndRejectsBadCredentialsBeforeContact() async throws {
        let source = Script([user] + (1...10).map { page in
            reply("[" + (0..<30).map { item(String(page * 10000 + $0)) }.joined(separator: ",") + "]")
        })
        let search = GistSearch(scope: .apple, transport: source)
        await #expect(throws: ManualError.credentials) { try await search.candidates(token: "bad\n") }
        #expect(await source.urls.isEmpty)
        await #expect(throws: ManualError.tooLarge) { try await search.candidates(token: "synthetic") }
        #expect(await source.urls.count == 11)
    }

    @Test func cancelledLookupDiscardsLatePageWithoutAnotherRequest() async throws {
        struct LatePage: ManualTransport {
            func send(_ request: URLRequest, limit: Int) throws -> ManualResponse {
                let headers = ["content-type": "application/json"]
                if request.url?.path == "/user" {
                    return ManualResponse(status: 200, headers: headers, data: Data(#"{"id":42}"#.utf8))
                }
                withUnsafeCurrentTask { $0?.cancel() }
                return ManualResponse(status: 200, headers: headers, data: Data("[]".utf8))
            }
        }
        let task = Task {
            try await GistSearch(scope: .apple, transport: LatePage()).candidates(token: "synthetic")
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func queryAllowanceIsRestrictedToFixedGitHubReads() throws {
        let valid = "https://api.github.com/gists?page=1"
        for endpoint in [valid, valid+"1", valid+"&x=y", "https://other.invalid/gists?page=1",
                         "https://api.github.com/user?page=1", "https://user@api.github.com/gists?page=1"] {
            var request = URLRequest(url: try #require(URL(string: endpoint)))
            #expect(GistSearch.permitsPage(request) == (endpoint == valid))
            request.httpMethod = "PATCH"
            #expect(!GistSearch.permitsPage(request))
        }
    }
}
