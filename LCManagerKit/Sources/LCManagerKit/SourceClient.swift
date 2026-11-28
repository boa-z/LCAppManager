import Foundation

public struct SourceClient: Sendable {
    static let catalogLimit = 5_000_000

    public init() {}

    public static func subscriptionURL(from input: String) throws -> URL {
        let address = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.utf8.count <= 4096 else { throw SourceError.invalidURL }
        if URLComponents(string: address)?.scheme != nil {
            return try url(from: address)
        }
        guard !address.isEmpty, !address.hasPrefix("/"),
              address.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw SourceError.invalidURL
        }
        return try url(from: "https://\(address)")
    }

    public static func url(from input: String) throws -> URL {
        let input = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.count <= 4096,
              var parts = URLComponents(string: input),
              parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil else {
            throw SourceError.invalidURL
        }
        parts.scheme = "https"
        parts.host = host.lowercased()
        parts.fragment = nil
        if parts.path.isEmpty { parts.path = "/" }
        if parts.port == 443 { parts.port = nil }
        guard let url = parts.url else { throw SourceError.invalidURL }
        return url
    }

    public func fetch(_ url: URL) async throws -> SourceCatalog {
        try await fetchDocument(url).catalog
    }

    public func fetchDocument(_ url: URL) async throws -> (catalog: SourceCatalog, data: Data) {
        let document = try await fetchResolvedDocument(url)
        return (document.catalog, document.data)
    }

    public func fetchResolvedDocument(_ url: URL) async throws -> (catalog: SourceCatalog, data: Data, responseURL: URL) {
        let url = try Self.url(from: url.absoluteString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 45
        let session = URLSession(configuration: configuration, delegate: HTTPSRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse,
              let location = response.url,
              let responseURL = try? Self.url(from: location.absoluteString) else {
            throw SourceError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            throw SourceError.httpStatus(response.statusCode)
        }
        guard response.expectedContentLength <= Self.catalogLimit else { throw SourceError.catalogTooLarge }

        var data = Data()
        if response.expectedContentLength > 0 {
            data.reserveCapacity(Int(response.expectedContentLength))
        }
        for try await byte in bytes {
            guard data.count < Self.catalogLimit else { throw SourceError.catalogTooLarge }
            data.append(byte)
        }
        try Task.checkCancellation()
        return (try SourceCatalog.decode(data, relativeTo: responseURL), data, responseURL)
    }

    private final class HTTPSRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let url = request.url,
                  (try? SourceClient.url(from: url.absoluteString)) != nil else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }
}
