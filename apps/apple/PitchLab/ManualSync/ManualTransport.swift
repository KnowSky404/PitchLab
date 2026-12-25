import Foundation

enum ManualError: Error, Equatable {
    case destination, credentials, missing, invalid, tooLarge, conflict, etag, network, uncertain, redirect
}

struct ManualResponse: Sendable {
    let status: Int
    let headers: [String: String]
    let data: Data
}

protocol ManualTransport: Sendable {
    func send(_ request: URLRequest, limit: Int) async throws -> ManualResponse
}

/// A transfer owns its session. Never follow a Location header, even within the
/// same origin. Basic and bearer authentication are supplied by the provider.
final class ManualHTTPS: NSObject, ManualTransport, URLSessionTaskDelegate {
    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 45
        return config
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        nil
    }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        Self.authentication(for: challenge.protectionSpace.authenticationMethod)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
        -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        Self.authentication(for: challenge.protectionSpace.authenticationMethod)
    }

    static func authentication(for method: String) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        method == NSURLAuthenticationMethodServerTrust
            ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
    }

    func send(_ request: URLRequest, limit: Int) async throws -> ManualResponse {
        guard let url = request.url, url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.fragment == nil,
              url.query == nil || GistSearch.permitsPage(request),
              limit > 0, limit <= 3 * ManualBackup.limit else { throw ManualError.destination }
        try Task.checkCancellation()
        let session = URLSession(configuration: Self.configuration(), delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw ManualError.invalid }
            guard http.url == url, !(300...399).contains(http.statusCode) else { throw ManualError.redirect }
            guard response.expectedContentLength <= Int64(limit) else { throw ManualError.tooLarge }
            var data = Data()
            for try await byte in bytes {
                guard data.count < limit else { throw ManualError.tooLarge }
                data.append(byte)
                if data.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            }
            try Task.checkCancellation()
            var headers: [String: String] = [:]
            for name in ["etag", "content-type", "link"] {
                headers[name] = http.value(forHTTPHeaderField: name)
            }
            return ManualResponse(status: http.statusCode, headers: headers, data: data)
        } catch let safe as ManualError {
            throw safe
        } catch {
            // Never propagate URL errors, challenge details or response bodies to the UI.
            throw ManualError.network
        }
    }
}
