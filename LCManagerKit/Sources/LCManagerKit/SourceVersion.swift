import Foundation

public struct SourceVersion: Decodable, Sendable {
    public let version: String
    public let buildVersion: String?
    public let date: String?
    public let localizedDescription: String?
    public let size: Int64?
    public let downloadURL: String?
    public let minOSVersion: String?
    public let maxOSVersion: String?
    var catalogURL: URL?

    private enum CodingKeys: String, CodingKey {
        case version, buildVersion, date, localizedDescription, size, downloadURL, minOSVersion, maxOSVersion
    }

    public var httpsDownloadURL: URL? {
        SourceCatalog.resourceURL(downloadURL, relativeTo: catalogURL)
    }

    var isValid: Bool {
        !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (size ?? 0) >= 0
    }
}
