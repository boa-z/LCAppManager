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

    public var httpsDownloadURL: URL? {
        guard let downloadURL else { return nil }
        return try? SourceClient.url(from: downloadURL)
    }

    var isValid: Bool {
        !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (size ?? 0) >= 0
    }
}
