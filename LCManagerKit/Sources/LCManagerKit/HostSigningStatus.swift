import Foundation

public struct HostSigningStatus: Sendable {
    public let bundleIdentifier: String
    public let groupIdentifier: String?
    public let groupAccessible: Bool
    public let store: String
    public let teamIdentifier: String?
    public let certificatePresent: Bool
    public let passwordPresent: Bool
    public let canManageCertificate: Bool
    public let storeCertificateImport: Bool
    public let builtInCertificateImport: Bool
    public let updated: Date?

    init?(_ fields: [String: Any]) {
        guard let bundle = fields["bundleIdentifier"] as? String,
              let groupAccessible = fields["groupAccessible"] as? Bool,
              let store = fields["store"] as? String,
              let certificate = fields["certificatePresent"] as? Bool,
              let password = fields["passwordPresent"] as? Bool,
              let canManage = fields["canManageCertificate"] as? Bool else { return nil }
        bundleIdentifier = bundle
        groupIdentifier = fields["groupIdentifier"] as? String
        self.groupAccessible = groupAccessible
        self.store = store
        teamIdentifier = fields["teamIdentifier"] as? String
        certificatePresent = certificate
        passwordPresent = password
        canManageCertificate = canManage
        storeCertificateImport = canManage && fields["storeCertificateImport"] as? Bool == true
        builtInCertificateImport = storeCertificateImport && fields["builtInCertificateImport"] as? Bool == true
        updated = fields["updated"] as? Date
    }
}
