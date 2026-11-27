public struct HostTweakItem: Decodable, Identifiable, Sendable {
    public enum Kind: String, Decodable, Sendable {
        case folder, framework, library, file
    }

    public let id: String
    public let name: String
    public let kind: Kind
    public let enabled: Bool
    public let editable: Bool
}

public struct HostAppTweakFolder: Decodable, Equatable, Sendable {
    public let selected: String
    public let folders: [String]?
}
