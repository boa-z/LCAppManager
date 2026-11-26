public struct HostDiagnostics: Sendable, Equatable {
    public enum Root: String, Sendable {
        case unavailable = "Unavailable"
        case rejected = "Rejected"
        case directory = "Directory found"
        case aliasesPrivate = "Aliases private root"
    }

    public let hasHomeHint: Bool
    public let hasDefaultsSelector: Bool
    public let hasSharedDefaultsSelector: Bool
    public let hasGroupPathSelector: Bool
    public let privateRoot: Root
    public let sharedRoot: Root

    var hasRuntimeHints: Bool {
        hasHomeHint || hasDefaultsSelector || hasSharedDefaultsSelector || hasGroupPathSelector
    }
}
