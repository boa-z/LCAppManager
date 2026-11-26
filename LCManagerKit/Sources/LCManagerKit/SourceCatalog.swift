import Foundation

public struct SourceCatalog: Decodable, Sendable {
    public let name: String
    public let apps: [SourceApp]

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
        }
    }
}
