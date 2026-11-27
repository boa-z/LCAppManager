import Foundation

public struct AppRepository: Sendable {
    public struct Snapshot: Sendable {
        public let host: HostInfo
        public let apps: [LCManagedApp]
        public let error: HostError?
        public let usesAppListPresentation: Bool

        init(host: HostInfo, apps: [LCManagedApp], error: HostError?, usesAppListPresentation: Bool = false) {
            self.host = host
            self.apps = apps
            self.error = error
            self.usesAppListPresentation = usesAppListPresentation
        }
    }

    private let host: any LCHostClient

    public init(host: any LCHostClient) {
        self.host = host
    }

    public func refresh() async -> Snapshot {
        await host.catalogSnapshot()
    }

    public func refreshAppList() async -> Snapshot {
        await host.appListSnapshot()
    }

    public static func filter(_ apps: [LCManagedApp], query: String) -> [LCManagedApp] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedStandardContains(query) || $0.bundleIdentifier.localizedStandardContains(query)
        }
    }
}
