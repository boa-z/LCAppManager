public struct HostLaunchPreferences: Decodable, Equatable, Sendable {
    public enum Orientation: Int, CaseIterable, Decodable, Sendable {
        case disabled, landscape, portrait
    }

    public enum Multitask: Int, CaseIterable, Decodable, Sendable {
        case automatic = 0
        case disabled = 1
        case enabled = 2
    }

    public struct Fixes: Decodable, Equatable, Sendable {
        public var fixFilePickerNew: Bool
        public var fixLocalNotification: Bool
        public var fixBackgroundTaskIdentifiers: Bool
        public var doSymlinkInbox: Bool

        var bridgeValues: [String: Bool] {
            [
                "fixFilePickerNew": fixFilePickerNew,
                "fixLocalNotification": fixLocalNotification,
                "fixBackgroundTaskIdentifiers": fixBackgroundTaskIdentifiers,
                "doSymlinkInbox": doSymlinkInbox
            ]
        }
    }

    public var orientation: Orientation
    public var multitask: Multitask
    public var helperProcesses: Bool
    public var fixes: Fixes?
    public var classicMode: Bool?
    public var selectedLanguage: String?
    public let availableLanguages: [String]?

    var bridgeValues: [String: Any] {
        var values: [String: Any] = [
            "orientation": orientation.rawValue, "multitask": multitask.rawValue, "helperProcesses": helperProcesses
        ]
        values["fixes"] = fixes?.bridgeValues
        values["classicMode"] = classicMode
        values["selectedLanguage"] = selectedLanguage
        return values
    }
}
