import Foundation

public struct HostMultipleInstances: Sendable {
    public enum Instance: String, Identifiable, Sendable {
        case primary = "livecontainer"
        case second = "livecontainer2"
        case third = "livecontainer3"

        public var id: Self { self }

        public var name: String {
            switch self {
            case .primary: "LiveContainer"
            case .second: "LiveContainer2"
            case .third: "LiveContainer3"
            }
        }
    }

    public enum InstallationOption: String, Sendable {
        case gameCategory, gameMode
    }

    public enum ArchiveResult: Sendable {
        case share(URL), opened, busy, unavailable, failed(String?)
    }

    public let priority: [Instance]
    public let primary: Bool
    public let canInstall: Bool
    public let builtInSideStore: Bool
    public let store: String
    public let gameCategory: Bool
    public let gameMode: Bool

    init?(_ fields: [String: Any]) {
        guard let rawPriority = fields["priority"] as? [String],
              let primary = fields["primary"] as? Bool,
              let canInstall = fields["canInstall"] as? Bool,
              let builtInSideStore = fields["builtInSideStore"] as? Bool,
              let store = fields["store"] as? String,
              let gameCategory = fields["gameCategory"] as? Bool,
              let gameMode = fields["gameMode"] as? Bool else { return nil }
        let priority = rawPriority.compactMap(Instance.init(rawValue:))
        guard priority.count == rawPriority.count, Set(priority).count == priority.count,
              priority.contains(.primary) else { return nil }
        self.priority = priority
        self.primary = primary
        self.canInstall = canInstall
        self.builtInSideStore = builtInSideStore
        self.store = store
        self.gameCategory = gameCategory
        self.gameMode = gameMode
    }
}
