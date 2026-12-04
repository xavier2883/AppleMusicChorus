import Foundation

public protocol HTTPClient: Sendable {
    func get(url: URL, headers: [String: String], timeout: TimeInterval) async throws -> (Data, Int)
}

public final class URLSessionHTTPClient: HTTPClient, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 5.0
            config.timeoutIntervalForResource = 6.0
            config.waitsForConnectivity = false
            self.session = URLSession(configuration: config)
        }
    }

    public func get(url: URL, headers: [String: String] = [:], timeout: TimeInterval = 4.0) async throws -> (Data, Int) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        for (k, v) in headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, response) = try await session.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        return (data, status)
    }
}
