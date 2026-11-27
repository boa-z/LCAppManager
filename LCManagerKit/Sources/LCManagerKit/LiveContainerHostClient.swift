import Foundation

public struct LiveContainerHostClient: LCHostClient {
    private let probe = LiveContainerProbe()
    private let readCatalog: @Sendable () -> Data?
    private let readAppList: @Sendable () -> Data?

    public init() {
        readCatalog = RuntimeCatalogProvider.read
        readAppList = RuntimeCatalogProvider.readAppList
    }

    init(readCatalog: @escaping @Sendable () -> Data?, readAppList: @escaping @Sendable () -> Data? = { nil }) {
        self.readCatalog = readCatalog
        self.readAppList = readAppList
    }

    public func hostInfo() async -> HostInfo {
        await catalogSnapshot().host
    }

    public func listApps() async throws(HostError) -> [LCManagedApp] {
        let snapshot = await catalogSnapshot()
        if let error = snapshot.error { throw error }
        return snapshot.apps
    }

    public func catalogSnapshot() async -> AppRepository.Snapshot {
        let diagnostics = probe.inspect()
        if let data = readCatalog(), let apps = try? VisibleAppCatalog.decode(data) {
            let host = HostInfo(connection: .connected, capabilities: [.listApps], diagnostics: diagnostics)
            return AppRepository.Snapshot(host: host, apps: apps, error: nil)
        }
        let host = HostInfo(
            connection: diagnostics.hasRuntimeHints ? .unsupported : .disconnected,
            capabilities: [], diagnostics: diagnostics
        )
        return AppRepository.Snapshot(
            host: host, apps: [], error: diagnostics.hasRuntimeHints ? .visibilityUnavailable : .disconnected
        )
    }

    public func appListSnapshot() async -> AppRepository.Snapshot {
        guard let data = readAppList(), let apps = try? VisibleAppCatalog.decode(data, mode: .presentation) else {
            return await catalogSnapshot()
        }
        let host = HostInfo(connection: .connected, capabilities: [.listApps], diagnostics: probe.inspect())
        return AppRepository.Snapshot(host: host, apps: apps, error: nil, usesAppListPresentation: true)
    }
}
