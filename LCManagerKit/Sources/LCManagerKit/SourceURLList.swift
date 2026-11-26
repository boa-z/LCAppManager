import Foundation

public struct SourceURLList: Sendable {
    public static let maximumBytes = 1_000_000
    public let urls: [URL]
    public let invalidLines: [Int]
    public let duplicateCount: Int

    public init(text: String, excluding existing: Set<URL> = []) throws {
        guard text.utf8.count <= Self.maximumBytes else { throw SourceError.sourceListTooLarge }
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var urls: [URL] = []
        var invalidLines: [Int] = []
        var duplicateCount = 0
        var seen = existing
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (index, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            guard let url = try? SourceClient.url(from: trimmed) else {
                invalidLines.append(index + 1)
                continue
            }
            if seen.insert(url).inserted {
                urls.append(url)
            } else {
                duplicateCount += 1
            }
        }
        self.urls = urls
        self.invalidLines = invalidLines
        self.duplicateCount = duplicateCount
    }

    public static func encode(_ urls: [URL]) throws -> Data {
        let text = urls.map(\.absoluteString).joined(separator: "\n")
        let data = Data((text.isEmpty ? text : text + "\n").utf8)
        guard data.count <= maximumBytes else { throw SourceError.sourceListTooLarge }
        return data
    }

    public static func readText(from file: URL) throws -> String {
        let accessed = file.startAccessingSecurityScopedResource()
        defer { if accessed { file.stopAccessingSecurityScopedResource() } }

        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard data.count <= maximumBytes else { throw SourceError.sourceListTooLarge }
        guard let text = String(data: data, encoding: .utf8) else { throw SourceError.invalidSourceListEncoding }
        return text
    }
}
