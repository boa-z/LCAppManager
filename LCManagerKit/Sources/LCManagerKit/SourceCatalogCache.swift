import CryptoKit
import Foundation

public struct SourceCatalogCache: Sendable {
    private struct CacheEntry: Codable {
        let responseURL: String
        let data: Data
    }

    private static let fileLimit = SourceClient.catalogLimit + 16_384
    private let directory: URL?

    public init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("LCAppManagerSourceCatalogs", isDirectory: true)) {
        self.directory = directory
    }

    public func catalog(for url: URL) -> SourceCatalog? {
        guard let file = cacheFile(for: url), let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.fileLimit + 1),
              data.count <= Self.fileLimit else { return nil }
        if data.starts(with: "bplist00".utf8) {
            guard let entry = try? PropertyListDecoder().decode(CacheEntry.self, from: data),
                  entry.data.count <= SourceClient.catalogLimit,
                  let baseURL = try? SourceClient.url(from: entry.responseURL) else { return nil }
            return try? SourceCatalog.decode(entry.data, relativeTo: baseURL)
        }
        guard data.count <= SourceClient.catalogLimit else { return nil }
        return try? SourceCatalog.decode(data)
    }

    public func store(_ data: Data, for url: URL, responseURL: URL? = nil) {
        guard let directory, let file = cacheFile(for: url), data.count <= SourceClient.catalogLimit else { return }
        do {
            let contents: Data
            if let responseURL {
                let baseURL = try SourceClient.url(from: responseURL.absoluteString)
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                contents = try encoder.encode(CacheEntry(responseURL: baseURL.absoluteString, data: data))
            } else {
                contents = data
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try contents.write(to: file, options: .atomic)
        } catch {
            return
        }
    }

    public func remove(_ url: URL) {
        guard let file = cacheFile(for: url) else { return }
        try? FileManager.default.removeItem(at: file)
    }

    private func cacheFile(for url: URL) -> URL? {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        return directory?.appendingPathComponent(name).appendingPathExtension("json")
    }
}
