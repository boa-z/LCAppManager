import Foundation

struct VisibleAppCatalog: Decodable {
    static let maximumBytes = 1_000_000
    let version: Int
    let apps: [Entry]

    struct Entry: Decodable {
        let scope: String
        let directory: String
        let name: String
        let bundleIdentifier: String
        let version: String
    }

    static func decode(_ data: Data) throws(HostError) -> [LCManagedApp] {
        guard data.count <= maximumBytes,
              let catalog = try? JSONDecoder().decode(Self.self, from: data),
              catalog.version == 1 else { throw .visibilityUnavailable }
        var identities: Set<LCAppID> = []
        var apps: [LCManagedApp] = []
        for entry in catalog.apps {
            let scope: LCAppID.Scope
            switch entry.scope {
            case "private": scope = .private
            case "shared": scope = .shared
            default: throw .visibilityUnavailable
            }
            guard let id = LCAppID(scope: scope, relativeBundleDirectory: entry.directory),
                  identities.insert(id).inserted,
                  [entry.name, entry.bundleIdentifier, entry.version].allSatisfy({
                      !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                  }) else { throw .visibilityUnavailable }
            apps.append(LCManagedApp(
                id: id, name: entry.name, bundleIdentifier: entry.bundleIdentifier, version: entry.version
            ))
        }
        return apps.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
