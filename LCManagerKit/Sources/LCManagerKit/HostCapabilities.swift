public struct HostCapabilities: OptionSet, Sendable {
    public let rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    public static let listApps = Self(rawValue: 1 << 0)
}
