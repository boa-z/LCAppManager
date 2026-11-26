public struct HostInfo: Sendable, Equatable {
    public enum Connection: Sendable {
        case disconnected
        case unsupported
        case connected
        case demo
    }

    public let connection: Connection
    public let capabilities: HostCapabilities
    public let diagnostics: HostDiagnostics?

    public init(connection: Connection, capabilities: HostCapabilities, diagnostics: HostDiagnostics? = nil) {
        self.connection = connection
        self.capabilities = capabilities
        self.diagnostics = diagnostics
    }
}
