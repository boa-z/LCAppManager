public struct HostMultitaskSettings: Decodable, Sendable {
    public enum Mode: Int, Decodable, Sendable {
        case virtualWindow
        case nativeWindow
    }

    public enum Toggle: String, Sendable {
        case autoLaunch, maximized, bottomWindowBar, autoEndPiP, skipTerminatedScreen, restartTerminatedApp
        case oneAppOnStage, hideCollapsedDock, redirectURLToHost
    }

    public let mode: Mode?
    public let dockWidth: Double?
    private let toggles: [String: Bool]

    public subscript(setting: Toggle) -> Bool? {
        toggles[setting.rawValue]
    }
}
