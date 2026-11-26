public struct LCManagedApp: Identifiable, Hashable, Sendable {
    public let id: LCAppID
    public let name: String
    public let bundleIdentifier: String
    public let version: String

    public init(id: LCAppID, name: String, bundleIdentifier: String, version: String) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
    }
}
