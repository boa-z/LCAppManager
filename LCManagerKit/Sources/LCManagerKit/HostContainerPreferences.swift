import Foundation

public struct HostContainerPreferences: Decodable, Equatable, Sendable {
    public var name: String
    public var isolateAppGroup: Bool
    public var spoofIdentifierForVendor: Bool
    public var spoofedIdentifierForVendor: UUID?
    public private(set) var inUse: Bool?
    public private(set) var externalUnavailable: Bool?

    public init(name: String, isolateAppGroup: Bool, spoofIdentifierForVendor: Bool,
                spoofedIdentifierForVendor: UUID? = nil) {
        self.name = name
        self.isolateAppGroup = isolateAppGroup
        self.spoofIdentifierForVendor = spoofIdentifierForVendor
        self.spoofedIdentifierForVendor = spoofedIdentifierForVendor
    }

    var bridgeValues: [String: Any] {
        var values: [String: Any] = [
            "name": name, "isolateAppGroup": isolateAppGroup, "spoofIdentifierForVendor": spoofIdentifierForVendor
        ]
        values["spoofedIdentifierForVendor"] = spoofedIdentifierForVendor?.uuidString
        return values
    }
}
