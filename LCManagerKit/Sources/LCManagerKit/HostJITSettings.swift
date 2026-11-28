public struct HostJITSettings: Decodable, Sendable {
    public enum Backend: Int, CaseIterable, Sendable {
        case sideJITServer = 0
        case stikDebug = 1
        case jitStreamerLegacy = 2
        case stikDebugMultitask = 3
        case sideStore = 4
        case stosDebug = 5
        case stosDebugMultitask = 6
    }

    public let backend: Int
    public let address: String
    public let deviceUDID: String
}
