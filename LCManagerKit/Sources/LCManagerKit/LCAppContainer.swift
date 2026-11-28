public struct LCAppContainer: Decodable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let isExternal: Bool?
    public let ownerUnknown: Bool?
    public let previousOwner: String?

    public init(id: String, name: String, isExternal: Bool? = nil) {
        self.id = id
        self.name = name
        self.isExternal = isExternal
        self.ownerUnknown = nil
        self.previousOwner = nil
    }
}
