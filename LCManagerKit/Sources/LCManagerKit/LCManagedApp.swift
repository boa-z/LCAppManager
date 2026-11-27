public struct LCManagedApp: Identifiable, Hashable, Sendable {
    public let id: LCAppID
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let containers: [LCAppContainer]
    public let defaultContainerID: String?

    public init(id: LCAppID, name: String, bundleIdentifier: String, version: String,
                containers: [LCAppContainer] = [], defaultContainerID: String? = nil) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.containers = containers
        self.defaultContainerID = defaultContainerID
    }
}
