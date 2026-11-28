import Foundation

public struct SourceApp: Decodable, Identifiable, Sendable {
    public var id: String { bundleIdentifier }
    public let name: String
    public let bundleIdentifier: String
    public let developerName: String?
    public let subtitle: String?
    public let iconURL: URL?
    public let tintColor: String?
    public let isBeta: Bool
    public let localizedDescription: String?
    public let versions: [SourceVersion]

    public var installableRelease: SourceVersion? {
        versions.first { $0.httpsDownloadURL != nil }
    }

    private enum CodingKeys: String, CodingKey {
        case name, bundleIdentifier, developerName, subtitle, iconURL, tintColor, beta, localizedDescription, versions
        case version, versionDate, versionDescription, size, downloadURL
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let catalogURL = decoder.userInfo[.sourceCatalogURL] as? URL
        name = try fields.decode(String.self, forKey: .name)
        bundleIdentifier = try fields.decode(String.self, forKey: .bundleIdentifier)
        developerName = try? fields.decode(String.self, forKey: .developerName)
        subtitle = try? fields.decode(String.self, forKey: .subtitle)
        iconURL = SourceCatalog.resourceURL(try? fields.decode(String.self, forKey: .iconURL), relativeTo: catalogURL)
        tintColor = try? fields.decode(String.self, forKey: .tintColor)
        isBeta = (try? fields.decode(Bool.self, forKey: .beta)) ?? false
        localizedDescription = (try? fields.decode(String.self, forKey: .localizedDescription))
            ?? (try? fields.decode(String.self, forKey: .versionDescription))
        let releases = (try? fields.decode([SourceCatalogRecord<SourceVersion>].self, forKey: .versions))?
            .compactMap(\.value).filter(\.isValid) ?? []
        if !releases.isEmpty {
            versions = releases.map { release in
                var release = release
                release.catalogURL = catalogURL
                return release
            }
        } else if let version = try? fields.decode(String.self, forKey: .version) {
            let release = SourceVersion(
                version: version,
                buildVersion: nil,
                date: try? fields.decode(String.self, forKey: .versionDate),
                localizedDescription: try? fields.decode(String.self, forKey: .versionDescription),
                size: try? fields.decode(Int64.self, forKey: .size),
                downloadURL: try? fields.decode(String.self, forKey: .downloadURL),
                minOSVersion: nil,
                maxOSVersion: nil,
                catalogURL: catalogURL
            )
            versions = release.isValid ? [release] : []
        } else {
            versions = []
        }
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
