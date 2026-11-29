import Foundation

public struct LCManagedApp: Identifiable, Hashable, Sendable {
    public let id: LCAppID
    public let name: String
    public let bundleIdentifier: String
    public let version: String
    public let containers: [LCAppContainer]
    public let defaultContainerID: String?
    public let remark: String?
    public let needsJIT: Bool
    public let is32Bit: Bool
    public let lastLaunched: Date?
    public let installationDate: Date?
    public let isHidden: Bool
    public let isLocked: Bool
    let multitask: HostLaunchPreferences.Multitask?

    public init(id: LCAppID, name: String, bundleIdentifier: String, version: String,
                containers: [LCAppContainer] = [], defaultContainerID: String? = nil,
                remark: String? = nil, needsJIT: Bool = false, is32Bit: Bool = false,
                lastLaunched: Date? = nil, installationDate: Date? = nil, isHidden: Bool = false, isLocked: Bool = false,
                multitask: HostLaunchPreferences.Multitask? = nil) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.containers = containers
        self.defaultContainerID = defaultContainerID
        self.remark = remark
        self.needsJIT = needsJIT
        self.is32Bit = is32Bit
        self.lastLaunched = lastLaunched
        self.installationDate = installationDate
        self.isHidden = isHidden
        self.isLocked = isLocked
        self.multitask = multitask
    }
}
