import Foundation

public struct HostStorageReport: Sendable {
    public enum Category: String, CaseIterable, Sendable {
        case bundles, containers, temporary, appGroup, tweaks, other
    }

    public struct AppUsage: Identifiable, Sendable {
        public var id: LCAppID { app.id }
        public let app: LCManagedApp
        public let bundleBytes: Int64
        public let containerBytes: [String: Int64]
        public let totalBytes: Int64
    }

    public let totalBytes: Int64
    public let categories: [Category: Int64]
    public let apps: [AppUsage]

    private struct Payload: Decodable {
        struct Usage: Decodable {
            let bundleBytes: Int64
            let containerBytes: [String: Int64]
        }

        let categories: [String: Int64]
        let apps: [Usage]
    }

    static func decode(_ data: Data) -> Self? {
        guard let apps = try? VisibleAppCatalog.decode(data),
              let payload = try? JSONDecoder().decode(Payload.self, from: data),
              apps.count == payload.apps.count else { return nil }
        var categories: [Category: Int64] = [:]
        for category in Category.allCases {
            guard let bytes = payload.categories[category.rawValue], bytes >= 0 else { return nil }
            categories[category] = bytes
        }
        guard let totalBytes = sum(categories.values) else { return nil }
        var usages: [AppUsage] = []
        for (app, usage) in zip(apps, payload.apps) {
            let localIDs = Set(app.containers.filter { $0.isExternal != true }.map(\.id))
            guard usage.containerBytes.keys.allSatisfy(localIDs.contains),
                  let appTotal = sum([usage.bundleBytes] + usage.containerBytes.values) else { return nil }
            usages.append(.init(app: app, bundleBytes: usage.bundleBytes,
                                containerBytes: usage.containerBytes, totalBytes: appTotal))
        }
        usages.sort {
            if $0.totalBytes != $1.totalBytes { return $0.totalBytes > $1.totalBytes }
            return $0.app.name.localizedCaseInsensitiveCompare($1.app.name) == .orderedAscending
        }
        return Self(totalBytes: totalBytes, categories: categories, apps: usages)
    }

    private static func sum(_ values: some Sequence<Int64>) -> Int64? {
        var total: Int64 = 0
        for value in values {
            guard value >= 0, value <= Int64.max - total else { return nil }
            total += value
        }
        return total
    }
}
