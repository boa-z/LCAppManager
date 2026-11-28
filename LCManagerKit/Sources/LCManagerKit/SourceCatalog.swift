import Foundation

public struct SourceCatalog: Decodable, Sendable {
    public let name: String
    public let subtitle: String?
    public let iconURL: URL?
    public let tintColor: String?
    public let apps: [SourceApp]

    public var primaryIconURL: URL? {
        iconURL ?? apps.lazy.compactMap(\.iconURL).first
    }

    private enum CodingKeys: String, CodingKey {
        case name, subtitle, iconURL, tintColor, apps
    }

    public init(from decoder: any Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        name = try fields.decode(String.self, forKey: .name)
        subtitle = try? fields.decode(String.self, forKey: .subtitle)
        iconURL = (try? fields.decode(String.self, forKey: .iconURL)).flatMap { try? SourceClient.url(from: $0) }
        tintColor = try? fields.decode(String.self, forKey: .tintColor)
        apps = try fields.decode([SourceApp].self, forKey: .apps)
    }

    public static func decode(_ data: Data) throws -> Self {
        do {
            let catalog = try JSONDecoder().decode(Self.self, from: data)
            let identifiers = catalog.apps.map(\.bundleIdentifier)
            guard !catalog.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  Set(identifiers).count == identifiers.count,
                  catalog.apps.allSatisfy(\.isValid) else {
                throw SourceError.invalidCatalog
            }
            return catalog
        } catch {
            throw SourceError.invalidCatalog
        }
    }

    public func apps(matching query: String) -> [SourceApp] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedStandardContains(query)
                || $0.bundleIdentifier.localizedStandardContains(query)
                || $0.developerName?.localizedStandardContains(query) == true
                || $0.subtitle?.localizedStandardContains(query) == true
        }
    }
}
