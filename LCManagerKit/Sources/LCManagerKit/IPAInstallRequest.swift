import Foundation

public enum IPAInstallRequest: Equatable, Sendable {
    case archive(URL)
    case manifest(URL)

    public init(_ address: String) throws {
        let input = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard input.utf8.count <= 8192, let parts = URLComponents(string: input) else {
            throw IPAInstallError.invalidAddress
        }
        if parts.scheme?.lowercased() == "itms-services" {
            let items = parts.queryItems ?? []
            let manifestURLs = items.filter { $0.name == "url" }
            guard parts.user == nil, parts.password == nil, manifestURLs.count == 1,
                  items.contains(where: { $0.name == "action" && $0.value == "download-manifest" }),
                  let address = manifestURLs.first?.value, let url = try? SourceClient.url(from: address) else {
                throw IPAInstallError.invalidAddress
            }
            self = .manifest(url)
        } else {
            guard let url = try? SourceClient.url(from: input) else { throw IPAInstallError.invalidAddress }
            self = url.pathExtension.lowercased() == "plist" ? .manifest(url) : .archive(url)
        }
    }

    static func archiveURL(fromManifest data: Data) throws -> URL {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let items = plist["items"] as? [[String: Any]],
              let assets = items.first?["assets"] as? [[String: Any]],
              let package = assets.first(where: { $0["kind"] as? String == "software-package" }),
              let address = package["url"] as? String, let url = try? SourceClient.url(from: address) else {
            throw IPAInstallError.invalidManifest
        }
        return url
    }
}

public enum IPAInstallError: LocalizedError, Equatable, Sendable {
    case invalidAddress
    case invalidManifest
    case manifestTooLarge
    case invalidResponse
    case httpStatus(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidAddress: return "Enter an HTTPS archive or manifest URL, or an itms-services manifest link."
        case .invalidManifest: return "The manifest does not contain a valid HTTPS software package."
        case .manifestTooLarge: return "The installation manifest is too large."
        case .invalidResponse: return "The download server returned an invalid response."
        case .httpStatus(let status): return "The download server returned HTTP \(status)."
        }
    }
}
