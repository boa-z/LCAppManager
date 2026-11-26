public struct LCAppID: Hashable, Sendable {
    public enum Scope: String, Sendable {
        case `private` = "Private"
        case shared = "Shared"
    }

    public let scope: Scope
    public let relativeBundleDirectory: String

    public init?(scope: Scope, relativeBundleDirectory: String) {
        guard relativeBundleDirectory.hasSuffix(".app"),
              relativeBundleDirectory.count > 4,
              !relativeBundleDirectory.contains("/"),
              !relativeBundleDirectory.contains("\\"),
              !relativeBundleDirectory.contains("\0") else { return nil }
        self.scope = scope
        self.relativeBundleDirectory = relativeBundleDirectory
    }
}
