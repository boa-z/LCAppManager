import Foundation

public struct AppRepository: Sendable {
    public struct Snapshot: Sendable {
        public let host: HostInfo
        public let apps: [LCManagedApp]
        public let error: HostError?
    }

    private let host: any LCHostClient

    public init(host: any LCHostClient) {
        self.host = host
    }

    public func refresh() async -> Snapshot {
        let info = await host.hostInfo()
        guard info.capabilities.contains(.listApps) else {
            let error: HostError = info.connection == .disconnected ? .disconnected : .visibilityUnavailable
            return Snapshot(host: info, apps: [], error: error)
        }
        do {
            return Snapshot(host: info, apps: try await host.listApps(), error: nil)
        } catch {
            return Snapshot(host: info, apps: [], error: error)
        }
    }

    public static func filter(_ apps: [LCManagedApp], query: String) -> [LCManagedApp] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedStandardContains(query) || $0.bundleIdentifier.localizedStandardContains(query)
        }
    }
}
