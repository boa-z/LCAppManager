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

    private enum CodingKeys: String, CodingKey {
        case name, bundleIdentifier, developerName, subtitle, iconURL, tintColor, beta, localizedDescription, versions
        case version, versionDate, versionDescription, size, downloadURL
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        name = try fields.decode(String.self, forKey: .name)
        bundleIdentifier = try fields.decode(String.self, forKey: .bundleIdentifier)
        developerName = try fields.decodeIfPresent(String.self, forKey: .developerName)
        subtitle = try? fields.decode(String.self, forKey: .subtitle)
        iconURL = (try? fields.decode(String.self, forKey: .iconURL)).flatMap { try? SourceClient.url(from: $0) }
        tintColor = try? fields.decode(String.self, forKey: .tintColor)
        isBeta = (try? fields.decode(Bool.self, forKey: .beta)) ?? false
        localizedDescription = try fields.decodeIfPresent(String.self, forKey: .localizedDescription)
        if let releases = try fields.decodeIfPresent([SourceVersion].self, forKey: .versions) {
            versions = releases
        } else if let version = try fields.decodeIfPresent(String.self, forKey: .version) {
            versions = [try SourceVersion(
                version: version,
                buildVersion: nil,
                date: fields.decodeIfPresent(String.self, forKey: .versionDate),
                localizedDescription: fields.decodeIfPresent(String.self, forKey: .versionDescription),
                size: fields.decodeIfPresent(Int64.self, forKey: .size),
                downloadURL: fields.decodeIfPresent(String.self, forKey: .downloadURL),
                minOSVersion: nil,
                maxOSVersion: nil
            )]
        } else {
            versions = []
        }
    }

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && versions.allSatisfy(\.isValid)
    }
}
