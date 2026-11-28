import Foundation

public actor WebsiteAssociationClient {
    private struct CachedDocument {
        let association: WebsiteAssociation?
        let fetchedAt: Date
    }

    private let session: URLSession
    private var documents: [URL: CachedDocument] = [:]

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 6
        session = URLSession(configuration: configuration)
    }

    public func bundleIdentifiers(for url: URL) async -> [String] {
        guard url.scheme?.lowercased() == "https", let host = url.host,
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return [] }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host.lowercased()
        guard let origin = components.url else { return [] }
        if let cached = documents[origin], Date().timeIntervalSince(cached.fetchedAt) < 300 {
            return cached.association?.bundleIdentifiers(for: url) ?? []
        }
        let path = "apple-app-site-association"
        var association = await fetch(origin.appendingPathComponent(".well-known").appendingPathComponent(path))
        if association == nil, !Task.isCancelled {
            association = await fetch(origin.appendingPathComponent(path))
        }
        if !Task.isCancelled {
            if documents.count >= 32 { documents.removeAll() }
            documents[origin] = CachedDocument(association: association, fetchedAt: Date())
        }
        return association?.bundleIdentifiers(for: url) ?? []
    }

    private func fetch(_ url: URL) async -> WebsiteAssociation? {
        do {
            let (bytes, response) = try await session.bytes(from: url, delegate: NoRedirects())
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  response.expectedContentLength <= WebsiteAssociation.maximumBytes else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < WebsiteAssociation.maximumBytes else { return nil }
                data.append(byte)
            }
            return try JSONDecoder().decode(WebsiteAssociation.self, from: data)
        } catch {
            return nil
        }
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            nil
        }
    }
}
