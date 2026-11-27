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
        let containers: [LCAppContainer]?
        let defaultContainerID: String?
        let remark: String?
        let isJITNeeded: Bool?
        let is32bit: Bool?
        let lastLaunched: Date?
        let installationDate: Date?
        let isHidden: Bool?
        let isLocked: Bool?
    }

    static func decode(_ data: Data, protectedOnly: Bool = false) throws(HostError) -> [LCManagedApp] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard data.count <= maximumBytes,
              let catalog = try? decoder.decode(Self.self, from: data),
              catalog.version == 1 else { throw .visibilityUnavailable }
        var identities: Set<LCAppID> = []
        var apps: [LCManagedApp] = []
        for entry in catalog.apps {
            let isProtected = entry.isHidden == true || entry.isLocked == true
            guard isProtected == protectedOnly else { throw .visibilityUnavailable }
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
            let containers = entry.containers ?? []
            let containerIDs = Set(containers.map(\.id))
            guard containerIDs.count == containers.count else { throw .visibilityUnavailable }
            apps.append(LCManagedApp(
                id: id, name: entry.name, bundleIdentifier: entry.bundleIdentifier, version: entry.version,
                containers: containers, defaultContainerID: entry.defaultContainerID.flatMap {
                    containerIDs.contains($0) ? $0 : nil
                }, remark: entry.remark, needsJIT: entry.isJITNeeded ?? false, is32Bit: entry.is32bit ?? false,
                lastLaunched: entry.lastLaunched, installationDate: entry.installationDate,
                isHidden: entry.isHidden ?? false, isLocked: entry.isLocked ?? false
            ))
        }
        return apps
    }
}
