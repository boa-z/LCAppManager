import CryptoKit
import Foundation

public struct SourceCatalogCache: Sendable {
    private let directory: URL?

    public init(directory: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("LCAppManagerSourceCatalogs", isDirectory: true)) {
        self.directory = directory
    }

    public func catalog(for url: URL) -> SourceCatalog? {
        guard let file = cacheFile(for: url), let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: SourceClient.catalogLimit + 1),
              data.count <= SourceClient.catalogLimit else { return nil }
        return try? SourceCatalog.decode(data)
    }

    public func store(_ data: Data, for url: URL) {
        guard let directory, let file = cacheFile(for: url), data.count <= SourceClient.catalogLimit else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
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
