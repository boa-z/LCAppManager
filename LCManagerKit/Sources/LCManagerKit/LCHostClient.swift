public protocol LCHostClient: Sendable {
    func hostInfo() async -> HostInfo
    func listApps() async throws(HostError) -> [LCManagedApp]
    func catalogSnapshot() async -> AppRepository.Snapshot
    func appListSnapshot() async -> AppRepository.Snapshot
}

public extension LCHostClient {
    func appListSnapshot() async -> AppRepository.Snapshot {
        await catalogSnapshot()
    }

    func catalogSnapshot() async -> AppRepository.Snapshot {
        let info = await hostInfo()
        guard info.capabilities.contains(.listApps) else {
            let error: HostError = info.connection == .disconnected ? .disconnected : .visibilityUnavailable
            return AppRepository.Snapshot(host: info, apps: [], error: error)
        }
        do {
            return AppRepository.Snapshot(host: info, apps: try await listApps(), error: nil)
        } catch {
            return AppRepository.Snapshot(host: info, apps: [], error: error)
        }
    }
}
