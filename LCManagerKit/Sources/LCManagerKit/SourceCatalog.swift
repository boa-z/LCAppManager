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
        iconURL = Self.resourceURL(try? fields.decode(String.self, forKey: .iconURL),
                                   relativeTo: decoder.userInfo[.sourceCatalogURL] as? URL)
        tintColor = try? fields.decode(String.self, forKey: .tintColor)
        let records = try fields.decodeIfPresent([SourceCatalogRecord<SourceApp>].self, forKey: .apps) ?? []
        apps = records.compactMap(\.value).filter(\.isValid)
        if !records.isEmpty && apps.isEmpty {
            throw SourceError.invalidCatalog
        }
    }

    public static func decode(_ data: Data, relativeTo baseURL: URL? = nil) throws -> Self {
        do {
            let decoder = JSONDecoder()
            if let baseURL {
                decoder.userInfo[.sourceCatalogURL] = try SourceClient.url(from: baseURL.absoluteString)
            }
            let catalog = try decoder.decode(Self.self, from: data)
            let identifiers = catalog.apps.map(\.bundleIdentifier)
            guard !catalog.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  Set(identifiers).count == identifiers.count else {
                throw SourceError.invalidCatalog
            }
            return catalog
        } catch {
            throw SourceError.invalidCatalog
        }
    }

    static func resourceURL(_ input: String?, relativeTo baseURL: URL?) -> URL? {
        guard let input = input?.trimmingCharacters(in: .whitespacesAndNewlines), !input.isEmpty,
              let resolved = URL(string: input, relativeTo: baseURL)?.absoluteURL else { return nil }
        return try? SourceClient.url(from: resolved.absoluteString)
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

struct SourceCatalogRecord<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: any Decoder) throws {
        value = try? Value(from: decoder)
    }
}

extension CodingUserInfoKey {
    static let sourceCatalogURL = CodingUserInfoKey(rawValue: "sourceCatalogURL")!
}
