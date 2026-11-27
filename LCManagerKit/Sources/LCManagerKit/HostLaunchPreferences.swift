public struct HostLaunchPreferences: Decodable, Equatable, Sendable {
    public enum Orientation: Int, CaseIterable, Decodable, Sendable {
        case disabled, landscape, portrait
    }

    public enum Multitask: Int, CaseIterable, Decodable, Sendable {
        case automatic = 0
        case disabled = 1
        case enabled = 2
    }

    public var orientation: Orientation
    public var multitask: Multitask
    public var helperProcesses: Bool

    var bridgeValues: [String: Any] {
        ["orientation": orientation.rawValue, "multitask": multitask.rawValue, "helperProcesses": helperProcesses]
    }
}
