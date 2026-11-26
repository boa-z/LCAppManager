public protocol LCHostClient: Sendable {
    func hostInfo() async -> HostInfo
    func listApps() async throws(HostError) -> [LCManagedApp]
}
