import Foundation

public struct HostSigningCheck: Sendable {
    public let certificateStatus: Int?
    public let expiration: Date?
    public let teamIdentifier: String?
    public let testPassed: Bool?

    init(_ fields: NSDictionary) {
        certificateStatus = fields["status"] as? Int
        expiration = fields["expiration"] as? Date
        teamIdentifier = fields["teamIdentifier"] as? String
        testPassed = fields["passed"] as? Bool
    }
}
