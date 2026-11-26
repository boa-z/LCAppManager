public struct LiveContainerHostClient: LCHostClient {
    private let probe = LiveContainerProbe()

    public init() {}

    public func hostInfo() async -> HostInfo {
        let diagnostics = probe.inspect()
        return HostInfo(
            connection: diagnostics.hasRuntimeHints ? .unsupported : .disconnected,
            capabilities: [], diagnostics: diagnostics
        )
    }

    public func listApps() async throws(HostError) -> [LCManagedApp] {
        let info = await hostInfo()
        throw info.connection == .disconnected ? .disconnected : .visibilityUnavailable
    }
}
