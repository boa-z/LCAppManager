import Foundation

#if os(iOS)
import ObjectiveC
import UIKit
#endif

public struct HostActionClient: Sendable {
    public init() {}

    @MainActor
    public func matchesSourceLink(_ url: URL) -> Bool {
        matchesHostLink(url, route: "source")
    }

    @MainActor
    public func matchesInstallLink(_ url: URL) -> Bool {
        matchesHostLink(url, route: "install")
    }

    @MainActor
    public func appSort(mode: AppSortOrder? = nil, orderedApps: [LCManagedApp]? = nil,
                        includeHidden: Bool = false) -> HostAppSort? {
        var fields: [String: Any] = ["includeHidden": includeHidden]
        if let mode { fields["mode"] = mode.nativeValue }
        if let orderedApps {
            fields["order"] = orderedApps.map(AppSortOrder.nativeIdentifier(for:))
        }
        guard let reply = invoke(fields, using: "lcManagerAppSortV1:") as? [String: Any],
              let value = reply["mode"] as? String,
              let mode = AppSortOrder.allCases.first(where: { $0.nativeValue == value }),
              let order = reply["order"] as? [String] else { return nil }
        return HostAppSort(mode: mode, order: order)
    }

    @MainActor
    public var isSecondaryHost: Bool {
        hostScheme.map { $0 != "livecontainer" } ?? false
    }

    @MainActor
    private func matchesHostLink(_ url: URL, route: String) -> Bool {
        guard url.host?.lowercased() == route, let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "livecontainer" || scheme == hostScheme
    }

    @MainActor
    private var hostScheme: String? {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: "lcAppUrlScheme", argumentTypes: []) else { return nil }
        typealias ReadScheme = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let readScheme = unsafeBitCast(method_getImplementation(method), to: ReadScheme.self)
        guard let current = readScheme(UserDefaults.self, selector)?.takeUnretainedValue() as? String,
              !current.isEmpty else { return nil }
        return current.lowercased()
        #else
        return nil
        #endif
    }

    @MainActor
    public func hostVersion() -> String? {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: "lcMainBundle", argumentTypes: []) else { return nil }
        typealias HostBundle = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let readBundle = unsafeBitCast(method_getImplementation(method), to: HostBundle.self)
        guard let bundle = readBundle(UserDefaults.self, selector)?.takeUnretainedValue() as? Bundle,
              let version = bundle.infoDictionary?["CFBundleShortVersionString"] as? String,
              !version.isEmpty, version.utf8.count <= 64 else { return nil }
        if let revision = bundle.infoDictionary?["LCVersionInfo"] as? String,
           !revision.isEmpty, revision.utf8.count <= 160 {
            return "\(version)-\(revision)"
        }
        return version
        #else
        return nil
        #endif
    }

    @MainActor
    public func multipleInstances() -> HostMultipleInstances? {
        multipleInstances(["operation": "read"])
    }

    @MainActor
    public func setInstancePriority(_ order: [HostMultipleInstances.Instance],
                                    expected: [HostMultipleInstances.Instance]) -> HostMultipleInstances? {
        multipleInstances(["operation": "priority", "value": order.map(\.rawValue), "expected": expected.map(\.rawValue)])
    }

    @MainActor
    public func setInstanceOption(_ option: HostMultipleInstances.InstallationOption,
                                  enabled: Bool) -> HostMultipleInstances? {
        multipleInstances(["operation": option.rawValue, "value": enabled])
    }

    @MainActor
    private func multipleInstances(_ request: [String: Any]) -> HostMultipleInstances? {
        guard let fields = invoke(request as NSDictionary, using: "lcManagerMultipleHostsV1:") as? [String: Any]
        else { return nil }
        return HostMultipleInstances(fields)
    }

    @MainActor
    public func archiveInstance(_ instance: HostMultipleInstances.Instance,
                                builtInSideStore: Bool) async -> HostMultipleInstances.ArchiveResult {
        #if os(iOS)
        guard instance != .primary,
              let (method, selector) = bridgeMethod(named: "lcManagerArchiveHostV1:completion:",
                                                    resultType: "v", argumentTypes: ["@", "@?"]) else {
            return .unavailable
        }
        typealias Completion = @convention(block) (NSDictionary) -> Void
        typealias Archive = @convention(c) (AnyClass, Selector, NSDictionary, @escaping Completion) -> Void
        let archive = unsafeBitCast(method_getImplementation(method), to: Archive.self)
        return await withCheckedContinuation { continuation in
            archive(UserDefaults.self, selector, ["name": instance.name, "builtIn": builtInSideStore]) { result in
                switch result["state"] as? String {
                case "share":
                    guard let url = result["url"] as? URL, url.isFileURL,
                          url.lastPathComponent == "\(instance.name).ipa" else {
                        continuation.resume(returning: .failed(nil))
                        return
                    }
                    continuation.resume(returning: .share(url))
                case "opened": continuation.resume(returning: .opened)
                case "busy": continuation.resume(returning: .busy)
                case "unavailable": continuation.resume(returning: .unavailable)
                default: continuation.resume(returning: .failed(result["message"] as? String))
                }
            }
        }
        #else
        return .unavailable
        #endif
    }

    @MainActor
    public func signingStatus() -> HostSigningStatus? {
        signingSettings(["operation": "read"])
    }

    @MainActor
    public func importSigningCertificate(_ certificate: Data, password: String) -> HostSigningStatus? {
        signingSettings(["operation": "import", "certificate": certificate, "password": password])
    }

    @MainActor
    public func removeSigningCertificate() -> HostSigningStatus? {
        signingSettings(["operation": "remove"])
    }

    public enum StoreCertificateResult: String, Equatable, Sendable {
        case imported, missing, keychain, invalid, unavailable
    }

    @MainActor
    public func importBuiltInSigningCertificate() -> StoreCertificateResult {
        let response = invoke(["operation": "importBuiltIn"] as NSDictionary,
                              using: "lcManagerSigningSettingsV1:") as? [String: String]
        return response?["result"].flatMap(StoreCertificateResult.init(rawValue:)) ?? .unavailable
    }

    @MainActor
    public func signingCertificateStoreURL() -> URL? {
        invoke(["operation": "openStore"] as NSDictionary, using: "lcManagerSigningSettingsV1:") as? URL
    }

    @MainActor
    public func handleSigningStoreCallback(_ url: URL) -> StoreCertificateResult? {
        guard url.scheme?.lowercased() == "livecontainer" else { return nil }
        let resultURL: URL?
        switch url.host?.lowercased() {
        case "certificate":
            resultURL = invoke(url as NSURL, using: "lcManagerStoreCertificateCallbackV1:") as? URL
        case "manager-signing-result":
            resultURL = url
        default:
            return nil
        }
        let value = resultURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?
            .queryItems?.first(where: { $0.name == "result" })?.value
        return value.flatMap(StoreCertificateResult.init(rawValue:))
    }

    public func signingEntitlements(liveProcess: Bool) -> String? {
        let operation = liveProcess ? "liveProcessEntitlements" : "hostEntitlements"
        return invoke(["operation": operation] as NSDictionary, using: "lcManagerSigningSettingsV1:") as? String
    }

    @MainActor
    public func signingCheck(test: Bool) async -> HostSigningCheck? {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: "lcManagerSigningTaskV1:completion:",
                                                  resultType: "v", argumentTypes: ["@", "@?"]) else { return nil }
        typealias Completion = @convention(block) (NSDictionary) -> Void
        typealias Check = @convention(c) (AnyClass, Selector, NSString, @escaping Completion) -> Void
        let check = unsafeBitCast(method_getImplementation(method), to: Check.self)
        return await withCheckedContinuation { continuation in
            check(UserDefaults.self, selector, (test ? "test" : "validate") as NSString) {
                continuation.resume(returning: HostSigningCheck($0))
            }
        }
        #else
        return nil
        #endif
    }

    @MainActor
    public func canClearHostNotifications() -> Bool {
        (invoke("probe" as NSString, using: "lcManagerHostNotificationsV1:") as? NSNumber)?.boolValue == true
    }

    @MainActor
    public func clearHostNotifications() -> Bool {
        (invoke("clear" as NSString, using: "lcManagerHostNotificationsV1:") as? NSNumber)?.boolValue == true
    }

    @MainActor
    private func signingSettings(_ request: [String: Any]) -> HostSigningStatus? {
        guard let response = invoke(request as NSDictionary, using: "lcManagerSigningSettingsV1:") as? [String: Any] else {
            return nil
        }
        return HostSigningStatus(response)
    }

    public var canReadStorage: Bool {
        invoke("probe" as NSString, using: "lcManagerStorageV1:") is Data
    }

    public func storageReport() -> HostStorageReport? {
        guard let data = invoke("read" as NSString, using: "lcManagerStorageV1:") as? Data else { return nil }
        return HostStorageReport.decode(data)
    }

    public var canClearKeychain: Bool {
        (invoke(["operation": "capabilities"], using: "lcManagerKeychainCleanupV1:") as? [String: Bool])?["clearKeychain"] == true
    }

    public func clearKeychain() -> [Int32]? {
        guard let response = invoke(["operation": "clear"], using: "lcManagerKeychainCleanupV1:") as? [String: [Int32]],
              let errors = response["errors"], errors.count <= 5 else { return nil }
        return errors
    }

    public enum DataManagementFolder: String, CaseIterable, Sendable {
        case privateDocuments = "private"
        case appGroup = "shared"
        case hostBundle = "bundle"
    }

    public struct DataManagementFolders: Sendable {
        public let paths: [DataManagementFolder: String]
        public let canOpenFilza: Bool
    }

    public func dataManagementFolders() -> DataManagementFolders? {
        guard let result = invoke([:], using: "lcManagerDataManagementFoldersV1:") as? [String: Any],
              let paths = result["paths"] as? [String: String],
              let canOpenFilza = result["canOpenFilza"] as? Bool else { return nil }
        let available = DataManagementFolder.allCases.compactMap { folder -> (DataManagementFolder, String)? in
            guard let path = paths[folder.rawValue], path.hasPrefix("/") else { return nil }
            return (folder, path)
        }
        return DataManagementFolders(paths: Dictionary(uniqueKeysWithValues: available), canOpenFilza: canOpenFilza && canSwitchGuest)
    }

    @MainActor
    public func openDataManagementFolderInFilza(_ folder: DataManagementFolder) -> Bool {
        request(["operation": "openDataManagementFolder", "folder": folder.rawValue], using: "lcSwitchManagerGuestV1:")
    }

    public var canCleanUnusedData: Bool {
        dataCleanupCapabilities["cleanup"] == true
    }

    public var canClearIconCache: Bool {
        dataCleanupCapabilities["clearIconCache"] == true
    }

    private var dataCleanupCapabilities: [String: Bool] {
        invoke(["operation": "capabilities"], using: "lcManagerDataCleanupV1:") as? [String: Bool] ?? [:]
    }

    public func clearIconCache() -> Bool? {
        (invoke(["operation": "clearIconCache"], using: "lcManagerDataCleanupV1:") as? [String: Bool])?["complete"]
    }

    public var canClearTemporaryFiles: Bool {
        dataCleanupCapabilities["clearTemporaryFiles"] == true
    }

    public var canClearCaches: Bool {
        dataCleanupCapabilities["clearCaches"] == true
    }

    public struct CacheCleanup: Sendable {
        public let cleaned: Int
        public let incomplete: Bool
    }

    public func clearCaches() -> CacheCleanup? {
        guard let result = invoke(["operation": "clearCaches"], using: "lcManagerDataCleanupV1:") as? [String: Any],
              let cleaned = result["cleaned"] as? Int, cleaned >= 0,
              let incomplete = result["incomplete"] as? Bool else { return nil }
        return CacheCleanup(cleaned: cleaned, incomplete: incomplete)
    }

    public struct TemporaryFileCleanup: Sendable {
        public let removed: Int
        public let incomplete: Bool
    }

    public func clearTemporaryFiles() -> TemporaryFileCleanup? {
        guard let result = invoke(["operation": "clearTemporaryFiles"], using: "lcManagerDataCleanupV1:") as? [String: Any],
              let removed = result["removed"] as? Int, removed >= 0,
              let incomplete = result["incomplete"] as? Bool else { return nil }
        return TemporaryFileCleanup(removed: removed, incomplete: incomplete)
    }

    public struct UnusedDataReview: Sendable {
        public let count: Int
        fileprivate let ticket: String?
    }

    public struct UnusedDataCleanup: Sendable {
        public let removed: Int
        public let incomplete: Bool
    }

    public func reviewUnusedData() -> UnusedDataReview? {
        guard let reply = invoke(["operation": "review"], using: "lcManagerDataCleanupV1:") as? [String: Any],
              let count = reply["count"] as? Int, (0...8192).contains(count) else { return nil }
        let ticket = reply["ticket"] as? String
        guard count == 0 || ticket.flatMap(UUID.init(uuidString:)) != nil else { return nil }
        return UnusedDataReview(count: count, ticket: ticket)
    }

    public func cleanUnusedData(_ review: UnusedDataReview) -> UnusedDataCleanup? {
        guard review.count > 0, let ticket = review.ticket,
              let reply = invoke(["operation": "clean", "ticket": ticket], using: "lcManagerDataCleanupV1:") as? [String: Any],
              let removed = reply["removed"] as? Int, (0...review.count).contains(removed),
              let incomplete = reply["incomplete"] as? Bool else { return nil }
        return UnusedDataCleanup(removed: removed, incomplete: incomplete)
    }

    public var canMoveDanglingFolders: Bool {
        dataMigrationCapabilities["moveDangling"] == true
    }

    public var canTransferAppGroup: Bool {
        dataMigrationCapabilities["moveAppGroup"] == true
    }

    public enum AppStorageMove: String, Sendable {
        case moved, inUse, conflict, incomplete, failed
    }

    public func canMoveAppStorage(from scope: LCAppID.Scope, protected: Bool = false) -> Bool {
        let reply = invoke(["operation": "capabilities"], using: "lcManagerAppStorageV1:") as? [String: Bool]
        return reply?[scope == .private ? "toShared" : "toPrivate"] == true &&
            (!protected || reply?["protectedMove"] == true)
    }

    public func moveAppStorage(for app: LCManagedApp) -> AppStorageMove {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = "move"
        fields["expectedContainers"] = app.containers.map(\.id)
        if app.isLocked || app.isHidden {
            fields["expectedLocked"] = app.isLocked
            fields["expectedHidden"] = app.isHidden
        }
        let reply = invoke(fields, using: "lcManagerAppStorageV1:") as? [String: String]
        return reply?["state"].flatMap(AppStorageMove.init(rawValue:)) ?? .failed
    }

    private var dataMigrationCapabilities: [String: Bool] {
        invoke(["operation": "capabilities"], using: "lcManagerMoveDanglingFoldersV1:") as? [String: Bool] ?? [:]
    }

    public enum AppGroupTransferDirection: String, Sendable {
        case toPrivate = "moveAppGroupToPrivate"
        case toShared = "moveAppGroupToShared"
    }

    public enum AppGroupTransferResult: Sendable {
        case destinationNotEmpty
        case complete(moved: Int)
        case incomplete(moved: Int, remaining: Int)
    }

    public func transferAppGroup(_ direction: AppGroupTransferDirection) -> AppGroupTransferResult? {
        guard let result = invoke(["operation": direction.rawValue], using: "lcManagerMoveDanglingFoldersV1:") as? [String: Any],
              let state = result["state"] as? String else { return nil }
        if state == "destinationNotEmpty" { return .destinationNotEmpty }
        guard let moved = result["moved"] as? Int, moved >= 0,
              let remaining = result["remaining"] as? Int, remaining >= 0 else { return nil }
        switch state {
        case "complete" where remaining == 0: return .complete(moved: moved)
        case "incomplete" where remaining > 0: return .incomplete(moved: moved, remaining: remaining)
        default: return nil
        }
    }

    public struct DanglingFolderMigration: Sendable {
        public let dataMoved: Int
        public let tweaksMoved: Int
        public let skipped: Int
    }

    public func moveDanglingFolders() -> DanglingFolderMigration? {
        guard let reply = invoke(["operation": "move"], using: "lcManagerMoveDanglingFoldersV1:") as? [String: Int],
              let dataMoved = reply["dataMoved"], (0...8192).contains(dataMoved),
              let tweaksMoved = reply["tweaksMoved"], (0...8192).contains(tweaksMoved),
              let skipped = reply["skipped"], (0...16384).contains(skipped) else { return nil }
        return DanglingFolderMigration(dataMoved: dataMoved, tweaksMoved: tweaksMoved, skipped: skipped)
    }

    public var isAvailable: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcQueueManagerRequestV1:") != nil
        #else
        false
        #endif
    }

    public var canSwitchGuest: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcSwitchManagerGuestV1:") != nil
        #else
        false
        #endif
    }

    public var canCopyLaunchURL: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerCopyLaunchURLV1:") != nil
        #else
        false
        #endif
    }

    public var canExportHomeScreenItems: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerHomeScreenV1:") != nil
        #else
        false
        #endif
    }

    public enum HomeScreenItem: String, Sendable {
        case icon, profile
    }

    public enum ShortcutIconStyle: String, CaseIterable, Sendable {
        case light, dark, original
    }

    @MainActor
    public func homeScreenItem(_ item: HomeScreenItem, style: ShortcutIconStyle, for app: LCManagedApp,
                               container: LCAppContainer?) -> Data? {
        var fields = launchFields(for: app, container: container)
        fields["kind"] = item.rawValue
        fields["style"] = style.rawValue
        guard let bytes = invoke(fields, using: "lcManagerHomeScreenV1:") as? Data,
              !bytes.isEmpty, bytes.count <= (item == .icon ? 1_000_000 : 2_000_000) else { return nil }
        return bytes
    }

    public var canUninstallApps: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerUninstallV1:") != nil
        #else
        false
        #endif
    }

    public var canOpenDataFolder: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerDataFolderURLV1:") != nil
        #else
        false
        #endif
    }

    public func canOpenDataFolder(for app: LCManagedApp) -> Bool {
        #if os(iOS)
        bridgeMethod(named: dataFolderSelector(for: app, external: false)) != nil
        #else
        false
        #endif
    }

    public func canOpenDataFolder(for app: LCManagedApp, container: LCAppContainer) -> Bool {
        #if os(iOS)
        if container.isExternal == true {
            return bridgeMethod(named: dataFolderSelector(for: app, external: true)) != nil
        }
        return app.id.scope == .private && canOpenDataFolder(for: app)
        #else
        false
        #endif
    }

    public func uninstall(_ app: LCManagedApp, deleteData: Bool) -> HostContainerDeletion {
        guard app.id.scope == .private else { return .refused }
        var fields = containerRequest("uninstall", value: "", for: app)
        fields["deleteData"] = deleteData
        fields["expectedVersion"] = app.version
        if let installationDate = app.installationDate {
            fields["expectedInstallationDate"] = installationDate.timeIntervalSince1970
        } else {
            fields["expectedInstallationDate"] = NSNull()
        }
        guard let result = invoke(fields, using: "lcManagerUninstallV1:") as? [String: Bool],
              let cleanupPending = result["cleanupPending"] else {
            return .refused
        }
        return cleanupPending ? .cleanupPending : .deleted
    }

    public var canManageTweaks: Bool? {
        workspace(["operation": "capabilities"], as: [String: Bool].self)?["managesTweaks"]
    }

    public var canManageSourceSubscriptions: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerSourceSubscriptionsV1:") != nil
        #else
        false
        #endif
    }

    public enum SourceSubscriptionEdit {
        case read
        case migrate([URL])
        case add([URL])
        case remove(URL)
    }

    public struct SourceSubscriptions: Decodable {
        public let urls: [URL]
        public let changed: Bool
    }

    @MainActor
    public func sourceSubscriptions(_ edit: SourceSubscriptionEdit) throws -> SourceSubscriptions {
        let operation: String
        let urls: [URL]
        switch edit {
        case .read: (operation, urls) = ("read", [])
        case .migrate(let legacy): (operation, urls) = ("migrate", legacy)
        case .add(let additions): (operation, urls) = ("add", additions)
        case .remove(let url): (operation, urls) = ("remove", [url])
        }
        let normalized = try urls.map { try SourceClient.url(from: $0.absoluteString) }
        _ = try SourceURLList.encode(normalized)
        let fields: [String: Any] = ["operation": operation, "urls": normalized.map(\.absoluteString)]
        guard let data = invoke(fields, using: "lcManagerSourceSubscriptionsV1:") as? Data, data.count <= 1_048_576,
              let result = try? JSONDecoder().decode(SourceSubscriptions.self, from: data),
              result.urls.allSatisfy({ (try? SourceClient.url(from: $0.absoluteString)) == $0 }),
              Set(result.urls).count == result.urls.count else {
            throw SourceError.hostSubscriptionsUnavailable
        }
        return result
    }

    public var canManageProtectedApps: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerProtectedAppsV1:completion:", resultType: "v", argumentTypes: ["@", "@?"]) != nil &&
            workspace(["operation": "capabilities"], as: [String: Bool].self)?["managesProtection"] == true
        #else
        false
        #endif
    }

    public var canLaunchProtectedApps: Bool {
        #if os(iOS)
        canManageProtectedApps &&
            bridgeMethod(named: "lcManagerSwitchProtectedGuestV1:", argumentTypes: ["@"]) != nil
        #else
        false
        #endif
    }

    @MainActor
    public func protectedApps(authenticate: Bool = true) async -> [LCManagedApp]? {
        guard let data = await protectionRequest(["operation": authenticate ? "list" : "listActive"]) else { return nil }
        return try? VisibleAppCatalog.decode(data, mode: .protected)
    }

    public enum ProtectionChange: Equatable, Sendable {
        case changed, authenticationDeclined, refused
    }

    @MainActor
    public func updateProtection(_ action: HostProtectionAction, for app: LCManagedApp) async -> Bool {
        await changeProtection(action, for: app) == .changed
    }

    @MainActor
    public func changeProtection(_ action: HostProtectionAction, for app: LCManagedApp) async -> ProtectionChange {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = action.rawValue
        fields["expectedHidden"] = app.isHidden
        fields["expectedLocked"] = app.isLocked
        guard let data = await protectionRequest(fields),
              let result = try? JSONDecoder().decode([String: Bool].self, from: data) else { return .refused }
        if result["success"] == true { return .changed }
        return result["authenticationDeclined"] == true ? .authenticationDeclined : .refused
    }

    @MainActor
    public func newlyLockedAppSettings(for app: LCManagedApp, at destination: LCAppID? = nil) async -> LCManagedApp? {
        let id = destination ?? app.id
        var fields = launchFields(for: app, container: nil)
        fields["scope"] = id.scope.rawValue.lowercased()
        fields["directory"] = id.relativeBundleDirectory
        fields["operation"] = "readSettingsTarget"
        guard let data = await protectionRequest(fields),
              let apps = try? VisibleAppCatalog.decode(data, mode: .protected), apps.count == 1,
              let updated = apps.first, updated.id == id, updated.bundleIdentifier == app.bundleIdentifier,
              updated.isLocked, !updated.isHidden else { return nil }
        return updated
    }

    @MainActor
    public func closeNewlyLockedAppSettings(for app: LCManagedApp) async {
        var fields = launchFields(for: app, container: nil)
        fields["operation"] = "closeSettingsTarget"
        _ = await protectionRequest(fields)
    }

    @MainActor
    public func closeProtectionSession() async {
        _ = await protectionRequest(["operation": "close"])
    }

    @MainActor
    private func protectionRequest(_ fields: [String: Any]) async -> Data? {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: "lcManagerProtectedAppsV1:completion:",
                                                    resultType: "v", argumentTypes: ["@", "@?"]),
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        typealias Completion = @convention(block) (NSData?) -> Void
        typealias Request = @convention(c) (AnyClass, Selector, NSData, @escaping Completion) -> Void
        let request = unsafeBitCast(method_getImplementation(method), to: Request.self)
        return await withCheckedContinuation { continuation in
            request(UserDefaults.self, selector, data as NSData) { reply in
                continuation.resume(returning: reply as Data?)
            }
        }
        #else
        return nil
        #endif
    }

    public func icon(for app: LCManagedApp, dark: Bool) -> Data? {
        let protectedIcon = app.isHidden || app.isLocked
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["appearance"] = dark ? "dark" : "light"
        if protectedIcon {
            fields["expectedHidden"] = app.isHidden
            fields["expectedLocked"] = app.isLocked
        }
        let selector = protectedIcon ? "lcManagerProtectedAppIconV1:" : "lcManagerAppIconV1:"
        guard let data = invoke(fields, using: selector) as? Data, data.count <= 1_000_000 else {
            return nil
        }
        return data
    }

    public func canEditSettings(for scope: LCAppID.Scope) -> Bool {
        appSettings(["operation": "capabilities"])?[scope == .private ? "private" : "shared"] == true
    }

    public func canEditProtectedRemark(for scope: LCAppID.Scope) -> Bool {
        guard canEditProtectedLaunchPreferences, let capabilities = appSettings(["operation": "capabilities"]) else {
            return false
        }
        return capabilities["protectedRemark"] == true && capabilities[scope == .private ? "private" : "shared"] == true
    }

    public var canReadLaunchPreferences: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerLaunchPreferencesV1:") != nil
        #else
        false
        #endif
    }

    public var canEditProtectedLaunchPreferences: Bool {
        #if os(iOS)
        canManageProtectedApps && bridgeMethod(named: "lcManagerProtectedLaunchPreferencesV1:") != nil
        #else
        false
        #endif
    }

    public enum AppCompatibilitySetting: String, Sendable {
        case useHostBundleID, spoofSDKVersion
    }

    public struct JITScriptState: Sendable {
        public let loaded: Bool
        fileprivate let revision: String
    }

    public static let maximumJITScriptBytes = 512 * 1024

    @MainActor
    public func jitScriptState(for app: LCManagedApp) -> JITScriptState? {
        jitScriptRequest(for: app, script: nil, expected: nil)
    }

    @MainActor
    public func saveJITScript(_ script: Data, expected: JITScriptState, for app: LCManagedApp) -> JITScriptState? {
        guard script.count <= Self.maximumJITScriptBytes else { return nil }
        return jitScriptRequest(for: app, script: script, expected: expected.revision)
    }

    private func jitScriptRequest(for app: LCManagedApp, script: Data?, expected: String?) -> JITScriptState? {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = script == nil ? "read" : "save"
        fields["script"] = script
        fields["expected"] = expected
        if app.isLocked || app.isHidden {
            fields["expectedLocked"] = app.isLocked
            fields["expectedHidden"] = app.isHidden
        }
        guard let response = invoke(fields as NSDictionary, using: "lcManagerJITScriptV1:") as? [String: Any],
              let loaded = response["loaded"] as? Bool, let revision = response["revision"] as? String,
              loaded ? revision.utf8.count == 44 : revision.isEmpty else { return nil }
        return JITScriptState(loaded: loaded, revision: revision)
    }

    @MainActor
    public func appCompatibility(for app: LCManagedApp) -> [AppCompatibilitySetting: Bool] {
        compatibilitySettings(for: app, fields: ["operation": "read"]) ?? [:]
    }

    @MainActor
    public func saveAppCompatibility(_ setting: AppCompatibilitySetting, enabled: Bool,
                                     expected: Bool, for app: LCManagedApp) -> [AppCompatibilitySetting: Bool]? {
        compatibilitySettings(for: app, fields: [
            "operation": "save", "key": setting.rawValue, "value": enabled, "expected": expected
        ])
    }

    private func compatibilitySettings(for app: LCManagedApp,
                                       fields: [String: Any]) -> [AppCompatibilitySetting: Bool]? {
        var request: [String: Any] = launchFields(for: app, container: nil)
        request.merge(fields) { _, new in new }
        if app.isLocked || app.isHidden {
            request["expectedLocked"] = app.isLocked
            request["expectedHidden"] = app.isHidden
        }
        guard let reply = invoke(request, using: "lcManagerAppCompatibilityV1:") as? [String: Bool] else {
            return nil
        }
        var settings: [AppCompatibilitySetting: Bool] = [:]
        for (key, enabled) in reply {
            if let setting = AppCompatibilitySetting(rawValue: key) { settings[setting] = enabled }
        }
        return settings
    }

    public func launchPreferences(for app: LCManagedApp, includeLanguages: Bool = true,
                                  includeSelectedLanguage: Bool = false) -> HostLaunchPreferences? {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = "read"
        fields["includeLanguages"] = includeLanguages
        fields["includeClassicModeState"] = true
        if includeSelectedLanguage { fields["includeSelectedLanguage"] = true }
        return readLaunchPreferences(fields)
    }

    @MainActor
    public func saveLaunchPreferences(_ preferences: HostLaunchPreferences, expected: HostLaunchPreferences,
                                      for app: LCManagedApp) -> HostLaunchPreferences? {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = "save"
        fields["preferences"] = preferences.bridgeValues
        fields["expected"] = expected.bridgeValues
        return readLaunchPreferences(fields)
    }

    @MainActor
    public func protectedLaunchPreferences(for app: LCManagedApp,
                                           preferences: HostLaunchPreferences? = nil,
                                           expected: HostLaunchPreferences? = nil,
                                           includeLanguages: Bool = true,
                                           includeSelectedLanguage: Bool = false) -> HostLaunchPreferences? {
        guard app.isHidden || app.isLocked, (preferences == nil) == (expected == nil) else { return nil }
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = preferences == nil ? "read" : "save"
        if preferences == nil {
            fields["includeLanguages"] = includeLanguages
            fields["includeClassicModeState"] = true
            if includeSelectedLanguage { fields["includeSelectedLanguage"] = true }
        }
        fields["preferences"] = preferences?.bridgeValues
        fields["expected"] = expected?.bridgeValues
        fields["expectedHidden"] = app.isHidden
        fields["expectedLocked"] = app.isLocked
        return readLaunchPreferences(fields, using: "lcManagerProtectedLaunchPreferencesV1:")
    }

    private func readLaunchPreferences(_ fields: [String: Any],
                                       using selector: String = "lcManagerLaunchPreferencesV1:") -> HostLaunchPreferences? {
        guard let data = invoke(fields, using: selector) as? Data, data.count <= 16_384 else {
            return nil
        }
        return try? JSONDecoder().decode(HostLaunchPreferences.self, from: data)
    }

    @MainActor
    public func appTweakFolder(for app: LCManagedApp, selection: String? = nil,
                               expected: String? = nil) -> HostAppTweakFolder? {
        guard (selection == nil) == (expected == nil) else { return nil }
        var fields: [String: Any] = launchFields(for: app, container: nil)
        fields["operation"] = selection == nil ? "readTweakFolder" : "saveTweakFolder"
        fields["selection"] = selection
        fields["expectedSelection"] = expected
        let protected = app.isHidden || app.isLocked
        if protected {
            fields["expectedHidden"] = app.isHidden
            fields["expectedLocked"] = app.isLocked
        }
        let selector = protected ? "lcManagerProtectedLaunchPreferencesV1:" : "lcManagerLaunchPreferencesV1:"
        guard let data = invoke(fields, using: selector) as? Data, data.count <= 65_536 else { return nil }
        return try? JSONDecoder().decode(HostAppTweakFolder.self, from: data)
    }

    public func canManageContainers(for scope: LCAppID.Scope, protected: Bool = false) -> Bool {
        if protected {
            #if os(iOS)
            guard bridgeMethod(named: "lcManagerProtectedAppSettingsV1:") != nil else { return false }
            #else
            return false
            #endif
        }
        guard let capabilities = appSettings(["operation": "capabilities"]) else { return false }
        return capabilities["containerLifecycle"] == true &&
            capabilities[scope == .private ? "private" : "shared"] == true
    }

    public var canRebindPrivateContainers: Bool {
        appSettings(["operation": "capabilities"])?["rebindContainers"] == true
    }

    public func unusedContainers(for app: LCManagedApp) -> [LCAppContainer]? {
        let fields = containerRequest("listUnusedContainers", value: [], for: app)
        guard let data = invokeAppSettings(fields),
              data.count <= 1_000_000,
              let options = try? JSONDecoder().decode([LCAppContainer].self, from: data) else { return nil }
        return options.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public func bindContainers(_ identifiers: [String], to app: LCManagedApp) -> Bool {
        appSettings(containerRequest("bindContainers", value: identifiers, for: app))?["success"] == true
    }

    public func setRemark(_ remark: String, for app: LCManagedApp) -> Bool {
        setRemark(remark, expected: app.remark ?? "", for: app)
    }

    public func setRemark(_ remark: String, expected: String, for app: LCManagedApp) -> Bool {
        if app.isLocked || app.isHidden {
            var fields: [String: Any] = launchFields(for: app, container: nil)
            fields["operation"] = "setRemark"
            fields["value"] = remark
            fields["expected"] = expected
            fields["expectedLocked"] = app.isLocked
            fields["expectedHidden"] = app.isHidden
            guard let data = invoke(fields, using: "lcManagerProtectedLaunchPreferencesV1:") as? Data else {
                return false
            }
            return (try? JSONDecoder().decode([String: Bool].self, from: data))?["success"] == true
        }
        return updateAppSettings("setRemark", value: remark, expected: expected, app: app)
    }

    public func setDefaultContainer(_ container: LCAppContainer, for app: LCManagedApp) -> Bool {
        var fields = containerRequest("setDefaultContainer", value: container.id, for: app)
        fields["expected"] = app.defaultContainerID ?? ""
        return appSettings(fields)?["success"] == true
    }

    public func createContainer(named name: String, identity: UUID? = nil, for app: LCManagedApp) -> Bool {
        var fields = containerRequest("createContainer", value: name, for: app)
        fields["identity"] = identity?.uuidString
        return appSettings(fields)?["success"] == true
    }

    public var canBindExternalContainer: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerBindExternalContainerV1:") != nil
        #else
        false
        #endif
    }

    public func canBindExternalContainer(for app: LCManagedApp) -> Bool {
        #if os(iOS)
        bridgeMethod(named: externalContainerSelector(for: app)) != nil
        #else
        false
        #endif
    }

    public func bindExternalContainer(at url: URL, to app: LCManagedApp) -> Bool {
        let request = containerRequest("bindExternalContainer", value: url as NSURL, for: app)
        return (invoke(request as NSDictionary, using: externalContainerSelector(for: app)) as? NSNumber)?.boolValue == true
    }

    private func externalContainerSelector(for app: LCManagedApp) -> String {
        app.isLocked || app.isHidden ? "lcManagerBindProtectedExternalContainerV1:" : "lcManagerBindExternalContainerV1:"
    }

    public func unbindContainer(_ container: LCAppContainer, from app: LCManagedApp) -> Bool {
        changeContainers("unbindContainer", value: container.id, for: app)
    }

    public var canDeleteLocalContainers: Bool {
        appSettings(["operation": "capabilities"])?["deleteLocalContainer"] == true
    }

    public var canClearLocalContainerData: Bool {
        appSettings(["operation": "capabilities"])?["clearLocalContainerData"] == true
    }

    public var canClearContainerKeychain: Bool {
        appSettings(["operation": "capabilities"])?["clearContainerKeychain"] == true
    }

    public func clearContainerKeychain(_ container: LCAppContainer, in app: LCManagedApp) -> Bool {
        changeContainers("clearContainerKeychain", value: container.id, for: app)
    }

    public var canEditContainerPreferences: Bool {
        appSettings(["operation": "capabilities"])?["containerPreferences"] == true
    }

    public var canManageExternalContainerDetails: Bool {
        appSettings(["operation": "capabilities"])?["externalContainerPreferences"] == true
    }

    public func containerPreferences(for container: LCAppContainer, in app: LCManagedApp) -> HostContainerPreferences? {
        guard container.isExternal != true || canManageExternalContainerDetails else { return nil }
        var fields = containerRequest("containerPreferences", value: container.id, for: app)
        fields["expectedExternal"] = container.isExternal == true
        return readContainerPreferences(fields)
    }

    public func saveContainerPreferences(_ preferences: HostContainerPreferences, expected: HostContainerPreferences,
                                         for container: LCAppContainer, in app: LCManagedApp) -> HostContainerPreferences? {
        guard expected.externalUnavailable != true,
              container.isExternal != true || canManageExternalContainerDetails else { return nil }
        var fields = containerRequest("saveContainerPreferences", value: container.id, for: app)
        fields["expectedExternal"] = container.isExternal == true
        fields["preferences"] = preferences.bridgeValues
        fields["expectedPreferences"] = expected.bridgeValues
        return readContainerPreferences(fields)
    }

    @MainActor
    public func hasContainerDefaults(for container: LCAppContainer, in app: LCManagedApp) -> Bool {
        var fields = containerRequest("hasContainerDefaults", value: container.id, for: app)
        fields["panes"] = [String]()
        return invoke(fields, using: "lcManagerContainerDefaultsV1:") is Data
    }

    @MainActor
    public func containerDefaults(for container: LCAppContainer, in app: LCManagedApp, panes: [String] = [],
                                  editing row: HostContainerDefaultsPage.Row? = nil,
                                  to value: HostContainerDefaultsPage.Row.Value? = nil) -> HostContainerDefaultsPage? {
        guard (row == nil) == (value == nil) else { return nil }
        var fields = containerRequest("containerDefaults", value: container.id, for: app)
        fields["panes"] = panes
        if let row, let value {
            fields["row"] = row.id
            fields["key"] = row.key
            fields["preference"] = value.bridgeValue
        }
        guard let data = invoke(fields, using: "lcManagerContainerDefaultsV1:") as? Data else { return nil }
        return HostContainerDefaultsPage.decode(data)
    }

    public func deleteContainer(_ container: LCAppContainer, from app: LCManagedApp) -> HostContainerDeletion {
        guard container.isExternal != true else { return .refused }
        return containerDeletion("deleteContainer", container: container, app: app)
    }

    public func clearContainerData(_ container: LCAppContainer, in app: LCManagedApp) -> HostContainerDeletion {
        guard container.isExternal != true || canManageExternalContainerDetails else { return .refused }
        return containerDeletion("clearContainerData", container: container, app: app)
    }

    public func removeUnavailableExternalContainer(_ container: LCAppContainer, from app: LCManagedApp) -> Bool {
        container.isExternal == true && canManageExternalContainerDetails &&
            changeContainers("removeUnavailableExternalContainer", value: container.id, for: app)
    }

    public func preferences() -> [String: Bool]? {
        workspace(["operation": "preferences"], as: [String: Bool].self)
    }

    public func developerSettings() -> [String: Bool]? {
        workspace(["operation": "developerSettings"], as: [String: Bool].self)
    }

    public func setDeveloperPreference(_ preference: HostDeveloperPreference, enabled: Bool) -> [String: Bool]? {
        workspace(["operation": "setDeveloperPreference", "preference": preference.rawValue, "value": enabled],
                  as: [String: Bool].self)
    }

    public func resetSymbolOffsets() -> [String: Bool]? {
        workspace(["operation": "resetSymbolOffsets"], as: [String: Bool].self)
    }

    public enum DeveloperExport: String, Sendable {
        case exportDyld, exportMainBundle
    }

    public enum DeveloperExportResult: String, Sendable {
        case exported, exists, unavailable, failed
    }

    public struct DeveloperToolCapabilities: Sendable {
        public let canShowFLEX: Bool
        public let canResetSideStore: Bool
        public let canExportCertificate: Bool
    }

    public struct DeveloperCertificateExport: Sendable {
        public let profile: DeveloperExportResult
        public let certificate: DeveloperExportResult
        public let password: DeveloperExportResult
    }

    public enum DeveloperSideStoreResetResult: String, Sendable {
        case reset, unavailable, incomplete
    }

    public func developerToolCapabilities() -> DeveloperToolCapabilities? {
        guard let reply = developerTool("capabilities"), let flex = reply["canShowFLEX"] as? Bool else { return nil }
        return DeveloperToolCapabilities(canShowFLEX: flex,
                                         canResetSideStore: reply["canResetSideStore"] as? Bool == true,
                                         canExportCertificate: reply["canExportCertificate"] as? Bool == true)
    }

    public func canShowDeveloperFLEX() -> Bool? {
        developerToolCapabilities()?.canShowFLEX
    }

    public func resetDeveloperSideStore() -> DeveloperSideStoreResetResult {
        guard let state = developerTool("resetSideStore")?["state"] as? String else { return .unavailable }
        return DeveloperSideStoreResetResult(rawValue: state) ?? .unavailable
    }

    public func exportDeveloperFile(_ file: DeveloperExport) -> DeveloperExportResult {
        guard let state = developerTool(file.rawValue)?["state"] as? String else { return .unavailable }
        return DeveloperExportResult(rawValue: state) ?? .failed
    }

    public func exportDeveloperCertificate() -> DeveloperCertificateExport {
        let reply = invoke(["operation": "exportCertificate", "confirmed": true],
                           using: "lcManagerDeveloperToolsV1:") as? [String: String]
        func result(_ key: String) -> DeveloperExportResult {
            reply?[key].flatMap(DeveloperExportResult.init(rawValue:)) ?? .unavailable
        }
        return DeveloperCertificateExport(profile: result("profile"), certificate: result("certificate"),
                                          password: result("password"))
    }

    @MainActor
    public func showDeveloperFLEX() -> Bool {
        developerTool("showFLEX")?["state"] as? String == "shown"
    }

    private func developerTool(_ operation: String) -> [String: Any]? {
        invoke(["operation": operation], using: "lcManagerDeveloperToolsV1:") as? [String: Any]
    }

    public func setPreference(_ preference: HostPreference, enabled: Bool) -> [String: Bool]? {
        workspace(["operation": "setPreference", "preference": preference.rawValue, "value": enabled],
                  as: [String: Bool].self)
    }

    @MainActor
    public func emulatorPreference(for app: LCManagedApp? = nil, selection: String? = nil,
                                   expected: String? = nil) -> HostEmulatorPreference? {
        guard (selection == nil) == (expected == nil), app?.is32Bit != false else { return nil }
        var fields: [String: Any] = app.map { launchFields(for: $0, container: nil) } ?? [:]
        fields["operation"] = selection == nil ? "readEmulator" : "saveEmulator"
        fields["selection"] = selection
        fields["expectedSelection"] = expected
        let selector: String
        if let app {
            if app.isHidden || app.isLocked {
                fields["expectedHidden"] = app.isHidden
                fields["expectedLocked"] = app.isLocked
                selector = "lcManagerProtectedLaunchPreferencesV1:"
            } else {
                selector = "lcManagerLaunchPreferencesV1:"
            }
        } else {
            selector = "lcManagerWorkspaceV1:"
        }
        guard let data = invoke(fields, using: selector) as? Data else { return nil }
        return HostEmulatorPreference.decode(data)
    }

    public func hiddenAppPlaceholderCount() -> Int? {
        guard let presentation = workspace(["operation": "hiddenAppPresentation"], as: [String: Int].self) else {
            return nil
        }
        return max(0, presentation["placeholderCount"] ?? 0)
    }

    public func lockedAppPreviews() -> [LCManagedApp]? {
        guard let data = invoke(["operation": "lockedAppPresentation"], using: "lcManagerWorkspaceV1:") as? Data else {
            return nil
        }
        return try? VisibleAppCatalog.decode(data, mode: .lockedPreviews)
    }

    @MainActor
    public func jitSettings() -> HostJITSettings? {
        jitSettings(["operation": "read"])
    }

    @MainActor
    public func setJITBackend(_ backend: HostJITSettings.Backend) -> HostJITSettings? {
        jitSettings(["operation": "set", "field": "backend", "value": backend.rawValue])
    }

    @MainActor
    public func setJITAddress(_ address: String) -> HostJITSettings? {
        jitSettings(["operation": "set", "field": "address", "value": address])
    }

    @MainActor
    public func setJITDeviceUDID(_ udid: String) -> HostJITSettings? {
        jitSettings(["operation": "set", "field": "deviceUDID", "value": udid])
    }

    private func jitSettings(_ request: [String: Any]) -> HostJITSettings? {
        guard let data = invoke(request, using: "lcManagerJITSettingsV1:") as? Data,
              data.count <= 16384 else { return nil }
        return try? JSONDecoder().decode(HostJITSettings.self, from: data)
    }

    public func multitaskSettings() -> HostMultitaskSettings? {
        readMultitaskSettings(["operation": "read"])
    }

    public func setMultitaskToggle(_ setting: HostMultitaskSettings.Toggle, enabled: Bool) -> HostMultitaskSettings? {
        readMultitaskSettings(["operation": "set", "setting": setting.rawValue, "value": enabled])
    }

    public func setMultitaskMode(_ mode: HostMultitaskSettings.Mode) -> HostMultitaskSettings? {
        readMultitaskSettings(["operation": "set", "setting": "mode", "value": mode.rawValue])
    }

    public func setMultitaskDockWidth(_ width: Double) -> HostMultitaskSettings? {
        readMultitaskSettings(["operation": "set", "setting": "dockWidth", "value": width])
    }

    private func readMultitaskSettings(_ fields: [String: Any]) -> HostMultitaskSettings? {
        guard let data = invoke(fields, using: "lcManagerMultitaskSettingsV1:") as? Data,
              data.count <= 1024 else { return nil }
        return try? JSONDecoder().decode(HostMultitaskSettings.self, from: data)
    }

    public func tweaks(in path: [String]) -> [HostTweakItem]? {
        workspace(["operation": "listTweaks", "path": path], as: [HostTweakItem].self)?
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    public var canDeleteTweaks: Bool {
        workspace(["operation": "capabilities"], as: [String: Bool].self)?["deletesTweaks"] == true
    }

    public var canImportTweaks: Bool {
        workspace(["operation": "capabilities"], as: [String: Bool].self)?["importsTweaks"] == true
    }

    public var canSignTweaks: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerSignTweaksV1:completion:",
                     resultType: "v", argumentTypes: ["@", "@?"]) != nil &&
            request([:], using: "lcManagerCanSignTweaksV1:")
        #else
        false
        #endif
    }

    public enum TweakSigningResult: String, Sendable {
        case signed, failed, busy, unavailable
    }

    public struct AppSigningState: Sendable {
        public let requiresConfirmation: Bool
        public let busy: Bool
    }

    public enum AppSigningResult: String, Sendable {
        case signed, skipped, changed, busy, failed, unavailable
    }

    @MainActor
    public func appSigningState(for app: LCManagedApp) -> AppSigningState? {
        guard let reply = invoke(appSigningFields(for: app), using: "lcManagerAppSigningStateV1:") as? [String: Bool],
              let requiresConfirmation = reply["requiresConfirmation"], let busy = reply["busy"] else { return nil }
        return AppSigningState(requiresConfirmation: requiresConfirmation, busy: busy)
    }

    @MainActor
    public func forceSign(_ app: LCManagedApp, confirmedUnsigned: Bool,
                          progress: @escaping @MainActor @Sendable (Double) -> Void) async -> AppSigningResult {
        #if os(iOS)
        var fields = appSigningFields(for: app)
        fields["confirmedUnsigned"] = confirmedUnsigned
        guard let (method, selector) = bridgeMethod(named: "lcManagerForceSignV1:progress:completion:",
                                                    resultType: "v", argumentTypes: ["@", "@?", "@?"]),
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return .unavailable }
        typealias Completion = @convention(block) (NSString) -> Void
        typealias Progress = @convention(block) (Double) -> Void
        typealias Sign = @convention(c) (AnyClass, Selector, NSData, @escaping Progress, @escaping Completion) -> Void
        let sign = unsafeBitCast(method_getImplementation(method), to: Sign.self)
        return await withCheckedContinuation { continuation in
            sign(UserDefaults.self, selector, data as NSData, { fraction in
                guard fraction.isFinite, (0...1).contains(fraction) else { return }
                Task { @MainActor in progress(fraction) }
            }, { reply in
                continuation.resume(returning: AppSigningResult(rawValue: reply as String) ?? .failed)
            })
        }
        #else
        return .unavailable
        #endif
    }

    private func appSigningFields(for app: LCManagedApp) -> [String: Any] {
        var fields: [String: Any] = launchFields(for: app, container: nil)
        if app.isLocked || app.isHidden {
            fields["expectedHidden"] = app.isHidden
            fields["expectedLocked"] = app.isLocked
        }
        return fields
    }

    @MainActor
    public func signTweaks(in path: [String]) async -> TweakSigningResult {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: "lcManagerSignTweaksV1:completion:",
                                                    resultType: "v", argumentTypes: ["@", "@?"]),
              let data = try? JSONSerialization.data(withJSONObject: ["path": path]) else { return .unavailable }
        typealias Completion = @convention(block) (NSString) -> Void
        typealias Sign = @convention(c) (AnyClass, Selector, NSData, @escaping Completion) -> Void
        let sign = unsafeBitCast(method_getImplementation(method), to: Sign.self)
        return await withCheckedContinuation { continuation in
            sign(UserDefaults.self, selector, data as NSData) { result in
                continuation.resume(returning: TweakSigningResult(rawValue: result as String) ?? .failed)
            }
        }
        #else
        return .unavailable
        #endif
    }

    public func importTweak(from url: URL, in path: [String]) -> Bool {
        #if os(iOS)
        guard url.isFileURL, ["dylib", "framework"].contains(url.pathExtension) else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var accepted = false
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { coordinatedURL in
            accepted = workspace([
                "operation": "importTweak", "source": coordinatedURL.path, "name": url.lastPathComponent, "path": path
            ], as: [String: Bool].self)?["success"] == true
        }
        return error == nil && accepted
        #else
        return false
        #endif
    }

    public func deleteTweak(_ item: HostTweakItem, in path: [String]) -> Bool {
        workspace(["operation": "deleteTweak", "name": item.id, "path": path],
                  as: [String: Bool].self)?["success"] == true
    }

    public func createTweakFolder(named name: String, in path: [String]) -> Bool {
        workspace(["operation": "createTweakFolder", "name": name, "path": path],
                  as: [String: Bool].self)?["success"] == true
    }

    public func renameTweak(_ item: HostTweakItem, to name: String, in path: [String]) -> Bool {
        workspace(["operation": "renameTweak", "name": item.id, "newName": name, "path": path],
                  as: [String: Bool].self)?["success"] == true
    }

    public func setTweak(_ item: HostTweakItem, enabled: Bool, in path: [String]) -> Bool {
        workspace(["operation": "setTweakEnabled", "name": item.id, "value": enabled, "path": path],
                  as: [String: Bool].self)?["success"] == true
    }

    @MainActor
    public func switchGuest(to app: LCManagedApp, container: LCAppContainer? = nil) -> Bool {
        request(launchFields(for: app, container: container), using: "lcSwitchManagerGuestV1:")
    }

    public enum GuestLaunchResult: Sendable {
        case opened
        case nativeWindow(String)
        case classicJIT(String)
        case confirmRestart
        case refused(String?)
    }

    @MainActor
    public var hasBuiltInSideStore: Bool {
        builtInSideStore("probe") != nil
    }

    @MainActor
    public func builtInSideStoreIcon(dark: Bool) -> Data? {
        guard let icon = builtInSideStore(dark ? "iconDark" : "iconLight")?["icon"] as? Data,
              icon.count <= 1_000_000 else { return nil }
        return icon
    }

    @MainActor
    public func launchBuiltInSideStore(restartConfirmed: Bool) -> GuestLaunchResult {
        switch builtInSideStore(restartConfirmed ? "openConfirmed" : "open")?["state"] as? String {
        case "opened": return .opened
        case "confirmRestart": return .confirmRestart
        default: return .refused(nil)
        }
    }

    private func builtInSideStore(_ operation: String) -> [String: Any]? {
        invoke(operation as NSString, using: "lcManagerBuiltInSideStoreV1:") as? [String: Any]
    }

    @MainActor
    public func launcherSettings() -> (enabled: Bool, canEnable: Bool)? {
        guard let reply = invoke("read" as NSString, using: "lcManagerLauncherV1:") as? [String: Bool],
              let enabled = reply["enabled"], let canEnable = reply["canEnable"] else { return nil }
        return (enabled, canEnable)
    }

    @MainActor
    public func setDefaultLauncher(_ enabled: Bool) -> Bool {
        let reply = invoke((enabled ? "enable" : "disable") as NSString, using: "lcManagerLauncherV1:") as? [String: Bool]
        return reply?["enabled"] == enabled
    }

    @MainActor
    public func markLauncherReady() {
        _ = invoke("ready" as NSString, using: "lcManagerLauncherV1:")
    }

    @MainActor
    public func openOriginalLauncher() -> Bool {
        let reply = invoke("openStock" as NSString, using: "lcManagerLauncherV1:") as? [String: Bool]
        return reply?["accepted"] == true
    }

    @MainActor
    public func dispatchLauncherURL(_ url: URL) -> Bool {
        (invoke(url as NSURL, using: "lcManagerDispatchLauncherURLV1:") as? NSNumber)?.boolValue == true
    }

    @MainActor
    public var canOpenManualGuestLinks: Bool {
        #if os(iOS)
        bridgeMethod(named: "lcManagerResolveManualURLV1:") != nil
        #else
        false
        #endif
    }

    @MainActor
    public func associatedGuestLink(_ url: URL, bundleIdentifiers: [String]) -> AssociatedGuestLink? {
        let fields: [String: Any] = ["url": url.absoluteString, "associatedBundleIDs": bundleIdentifiers]
        guard let resolved = invoke(fields, using: "lcManagerResolveManualURLV1:") as? [String: Any] else { return nil }
        if resolved["state"] as? String == "authenticate" { return .authenticationRequired }
        return resolvedGuestLink(resolved).map { .ready(appName: $0.name, bundleIdentifier: $0.bundleIdentifier) }
    }

    public enum AssociatedGuestLink {
        case ready(appName: String, bundleIdentifier: String)
        case authenticationRequired
    }

    @MainActor
    public func launchRedirectedGuest(_ url: URL, supportsNativeWindows: Bool, manual: Bool = false,
                                      associatedBundleIdentifiers: [String]? = nil,
                                      restartConfirmed: Bool = false) async -> GuestLaunchResult? {
        var fields: [String: Any] = ["url": url.absoluteString]
        fields["associatedBundleIDs"] = associatedBundleIdentifiers
        let selector = manual ? "lcManagerResolveManualURLV1:" : "lcManagerResolveRedirectedURLV1:"
        guard var resolved = invoke(fields, using: selector) as? [String: Any] else {
            return manual ? .refused("No available app can open this link.") : nil
        }
        if resolved["state"] as? String == "authenticate" {
            fields["operation"] = manual ? "resolveManualURL" : "resolveURL"
            guard let response = await protectionRequest(fields),
                  let authorized = try? JSONSerialization.jsonObject(with: response) as? [String: Any] else { return nil }
            resolved = authorized
        }
        guard let app = resolvedGuestLink(resolved) else { return .refused("No available app can open this link.") }
        let container = app.containers.first { $0.id == app.defaultContainerID }
        return await launchGuest(app, container: container, supportsNativeWindows: supportsNativeWindows, openURL: url,
                                 manualLink: manual, associatedBundleIdentifiers: associatedBundleIdentifiers,
                                 restartConfirmed: restartConfirmed)
    }

    private func resolvedGuestLink(_ resolved: [String: Any]) -> LCManagedApp? {
        guard resolved["state"] as? String == "ready",
              let catalog = resolved["catalog"],
              let data = try? JSONSerialization.data(withJSONObject: catalog),
              let apps = (try? VisibleAppCatalog.decode(data)) ?? (try? VisibleAppCatalog.decode(data, mode: .protected)),
              apps.count == 1, let app = apps.first else {
            return nil
        }
        return app
    }

    @MainActor
    public func alternateLaunchUsesMultitask(for app: LCManagedApp, lockedPreview: Bool = false) -> Bool? {
        #if os(iOS)
        guard #available(iOS 16, *),
              bridgeMethod(named: "lcManagerLaunchInModeV1:completion:", resultType: "v",
                           argumentTypes: ["@", "@?"]) != nil else { return nil }
        let mode: HostLaunchPreferences.Multitask?
        if lockedPreview {
            mode = app.multitask
        } else if app.isLocked || app.isHidden {
            mode = protectedLaunchPreferences(for: app, includeLanguages: false)?.multitask
        } else {
            mode = launchPreferences(for: app, includeLanguages: false)?.multitask
        }
        guard let mode else { return nil }
        switch mode {
        case .enabled: return false
        case .disabled: return true
        case .automatic: return multitaskSettings()?[.autoLaunch].map { !$0 }
        }
        #else
        return nil
        #endif
    }

    @MainActor
    public func launchGuest(_ app: LCManagedApp, container: LCAppContainer? = nil,
                            supportsNativeWindows: Bool = false, openURL: URL? = nil,
                            manualLink: Bool = false,
                            associatedBundleIdentifiers: [String]? = nil,
                            multitaskOverride: Bool? = nil,
                            restartConfirmed: Bool = false,
                            signingProgress: (@MainActor @Sendable (Double) -> Void)? = nil) async -> GuestLaunchResult {
        let protectedLaunch = app.isHidden || app.isLocked
        var fields: [String: Any] = launchFields(for: app, container: container)
        fields["openURL"] = openURL?.absoluteString
        if manualLink { fields["manualLink"] = true }
        fields["associatedBundleIDs"] = associatedBundleIdentifiers
        if protectedLaunch {
            guard canLaunchProtectedApps || (manualLink && canOpenManualGuestLinks) else { return .refused(nil) }
            fields["expectedHidden"] = app.isHidden
            fields["expectedLocked"] = app.isLocked
        }
        #if os(iOS)
        fields["nativeWindow"] = supportsNativeWindows
        fields["multitaskOverride"] = multitaskOverride
        if restartConfirmed { fields["restartConfirmed"] = true }
        let methodName = multitaskOverride == nil ? "lcManagerLaunchMultitaskV1:completion:" : "lcManagerLaunchInModeV1:completion:"
        let launchMethod = bridgeMethod(named: methodName, resultType: "v", argumentTypes: ["@", "@?"])
        let progressMethod = signingProgress == nil ? nil : bridgeMethod(
            named: "lcManagerLaunchWithProgressV1:progress:completion:", resultType: "v", argumentTypes: ["@", "@?", "@?"]
        )
        if multitaskOverride != nil && launchMethod == nil && progressMethod == nil { return .refused(nil) }
        if launchMethod != nil || progressMethod != nil,
           let data = try? JSONSerialization.data(withJSONObject: fields) {
            typealias Completion = @convention(block) (NSDictionary) -> Void
            typealias Launch = @convention(c) (AnyClass, Selector, NSData, @escaping Completion) -> Void
            typealias Progress = @convention(block) (Double) -> Void
            typealias LaunchWithProgress = @convention(c) (AnyClass, Selector, NSData, @escaping Progress, @escaping Completion) -> Void
            let response: [String: String] = await withCheckedContinuation { continuation in
                let finish: Completion = { reply in
                    continuation.resume(returning: reply as? [String: String] ?? [:])
                }
                if let (method, selector) = progressMethod, let signingProgress {
                    let launch = unsafeBitCast(method_getImplementation(method), to: LaunchWithProgress.self)
                    launch(UserDefaults.self, selector, data as NSData, { fraction in
                        guard fraction.isFinite, (0...1).contains(fraction) else { return }
                        Task { @MainActor in signingProgress(fraction) }
                    }, finish)
                } else if let (method, selector) = launchMethod {
                    let launch = unsafeBitCast(method_getImplementation(method), to: Launch.self)
                    launch(UserDefaults.self, selector, data as NSData, finish)
                } else {
                    continuation.resume(returning: [:])
                }
            }
            switch response["state"] {
            case "opened": return .opened
            case "classic": break
            case "confirmRestart": return .confirmRestart
            case "classicJIT":
                guard let ticket = response["ticket"], UUID(uuidString: ticket) != nil else { return .refused(nil) }
                return .classicJIT(ticket)
            case "native":
                if supportsNativeWindows, let ticket = response["ticket"], UUID(uuidString: ticket) != nil {
                    return .nativeWindow(ticket)
                }
                return .refused(nil)
            default: return .refused(response["message"])
            }
        }
        #endif
        if manualLink {
            return request(fields, using: "lcManagerLaunchClassicLinkV1:") ? .opened : .refused(nil)
        }
        if protectedLaunch {
            return request(fields, using: "lcManagerSwitchProtectedGuestV1:") ? .opened : .refused(nil)
        }
        return request(fields, using: "lcSwitchManagerGuestV1:") ? .opened : .refused(nil)
    }

    #if os(iOS)
    @MainActor
    public func startClassicJIT(_ ticket: String, log: @escaping (String) -> Void) -> Bool {
        guard let (method, selector) = bridgeMethod(named: "lcManagerStartClassicJITV1:log:",
                                                    argumentTypes: ["@", "@?"]) else { return false }
        typealias Log = @convention(block) (NSString) -> Void
        typealias Start = @convention(c) (AnyClass, Selector, NSString, @escaping Log) -> Unmanaged<NSNumber>?
        let start = unsafeBitCast(method_getImplementation(method), to: Start.self)
        return start(UserDefaults.self, selector, ticket as NSString) { log($0 as String) }?
            .takeUnretainedValue().boolValue == true
    }

    @MainActor
    public func finishClassicJIT(_ ticket: String, run: Bool) -> Bool {
        guard let (method, selector) = bridgeMethod(named: "lcManagerFinishClassicJITV1:run:",
                                                    argumentTypes: ["@", "@"]) else { return false }
        typealias Finish = @convention(c) (AnyClass, Selector, NSString, NSNumber) -> Unmanaged<NSNumber>?
        let finish = unsafeBitCast(method_getImplementation(method), to: Finish.self)
        return finish(UserDefaults.self, selector, ticket as NSString, NSNumber(value: run))?
            .takeUnretainedValue().boolValue == true
    }

    @MainActor
    public func mountNativeWindow(_ ticket: String, status: @escaping (String) -> Void) -> UIViewController? {
        guard let (method, selector) = bridgeMethod(named: "lcManagerMountNativeWindowV1:status:",
                                                    argumentTypes: ["@", "@?"]) else { return nil }
        typealias Status = @convention(block) (NSString) -> Void
        typealias Mount = @convention(c) (AnyClass, Selector, NSString, @escaping Status) -> Unmanaged<UIViewController>?
        let mount = unsafeBitCast(method_getImplementation(method), to: Mount.self)
        return mount(UserDefaults.self, selector, ticket as NSString) { status($0 as String) }?.takeUnretainedValue()
    }

    @MainActor
    public func releaseNativeWindow(_ ticket: String) {
        guard let (method, selector) = bridgeMethod(named: "lcManagerReleaseNativeWindowV1:", resultType: "v") else { return }
        typealias Release = @convention(c) (AnyClass, Selector, NSString) -> Void
        unsafeBitCast(method_getImplementation(method), to: Release.self)(UserDefaults.self, selector, ticket as NSString)
    }
    #endif

    public func launchURL(for app: LCManagedApp, container: LCAppContainer? = nil) -> URL? {
        invoke(launchFields(for: app, container: container), using: "lcManagerCopyLaunchURLV1:") as? URL
    }

    public func dataFolderURL(for app: LCManagedApp, container: LCAppContainer) -> URL? {
        var fields = containerRequest("openDataFolder", value: container.id, for: app)
        fields["container"] = container.id
        guard app.id.scope == .private || container.isExternal == true,
              let url = invoke(fields, using: dataFolderSelector(for: app, external: container.isExternal == true)) as? URL,
              url.scheme == "shareddocuments" else { return nil }
        return url
    }

    private func dataFolderSelector(for app: LCManagedApp, external: Bool) -> String {
        if external { return "lcManagerExternalDataFolderURLV1:" }
        return app.isLocked || app.isHidden ? "lcManagerProtectedDataFolderURLV1:" : "lcManagerDataFolderURLV1:"
    }

    private func launchFields(for app: LCManagedApp, container: LCAppContainer?) -> [String: String] {
        var fields = [
            "scope": app.id.scope == .private ? "private" : "shared",
            "directory": app.id.relativeBundleDirectory, "bundleIdentifier": app.bundleIdentifier
        ]
        fields["container"] = container?.id
        return fields
    }

    public func requestInstall(from url: URL) -> Bool {
        guard let url = try? SourceClient.url(from: url.absoluteString) else { return false }
        return request(["kind": "install", "url": url.absoluteString], using: "lcQueueManagerRequestV1:")
    }

    public var canInstallLocalArchive: Bool {
        request(["operation": "capabilities"], using: "lcManagerLocalInstallV1:")
    }

    public enum LocalInstallState: Sendable {
        case installed(String?)
        case failed(String?)
        case choices([LocalInstallChoice])
        case hostReview
    }

    public struct LocalInstallChoice: Decodable, Identifiable, Sendable {
        public let id: UUID
        public let directory: String
        public let scope: String
        public let replaces: Bool
    }

    @MainActor
    public var canInstallInPlace: Bool {
        inPlaceInstall("capabilities")?["state"] as? String == "available"
    }

    @MainActor
    public func installStagedArchive(choice: UUID? = nil, onProgress: (Double) -> Void) async -> LocalInstallState {
        let operation = if let choice {
            "choose:\(choice.uuidString)"
        } else if inPlaceInstall("capabilities")?["replacementChoices"] as? Bool == true {
            "startReview"
        } else {
            "start"
        }
        var response = inPlaceInstall(operation)
        while response?["state"] as? String == "installing" {
            onProgress(response?["fraction"] as? Double ?? 0)
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
            } catch {
                return .failed(nil)
            }
            response = inPlaceInstall("status")
        }
        switch response?["state"] as? String {
        case "installed": return .installed(response?["message"] as? String)
        case "failed":
            if choice != nil { discardStagedArchive() }
            return .failed(response?["message"] as? String)
        case "choices":
            if let payload = response?["choices"] as? [[String: Any]], !payload.isEmpty,
               let bytes = try? JSONSerialization.data(withJSONObject: payload),
               let options = try? JSONDecoder().decode([LocalInstallChoice].self, from: bytes) {
                return .choices(options)
            }
            discardStagedArchive()
            return .failed(nil)
        default: return .hostReview
        }
    }

    @MainActor
    public func discardStagedArchive() {
        _ = inPlaceInstall("discard")
    }

    public func requestLocalInstall(from url: URL) -> Bool {
        #if os(iOS)
        guard url.isFileURL, ["ipa", "tipa"].contains(url.pathExtension.lowercased()) else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var accepted = false
        var error: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { coordinatedURL in
            accepted = request([
                "operation": "stage", "path": coordinatedURL.path, "name": url.lastPathComponent
            ], using: "lcManagerLocalInstallV1:")
        }
        return error == nil && accepted
        #else
        return false
        #endif
    }

    @MainActor
    public func openHostForLocalInstall() -> Bool {
        request(["operation": "open"], using: "lcManagerLocalInstallV1:")
    }

    @MainActor
    private func inPlaceInstall(_ operation: String) -> [String: Any]? {
        invoke(operation as NSString, using: "lcManagerInPlaceInstallV1:") as? [String: Any]
    }

    private func request(_ fields: [String: Any], using name: String) -> Bool {
        (invoke(fields, using: name) as? NSNumber)?.boolValue == true
    }

    private func updateAppSettings(_ operation: String, value: String, expected: String, app: LCManagedApp) -> Bool {
        appSettings([
            "operation": operation, "value": value, "expected": expected,
            "scope": app.id.scope == .private ? "private" : "shared",
            "directory": app.id.relativeBundleDirectory, "bundleIdentifier": app.bundleIdentifier
        ])?["success"] == true
    }

    private func changeContainers(_ operation: String, value: String, for app: LCManagedApp) -> Bool {
        appSettings(containerRequest(operation, value: value, for: app))?["success"] == true
    }

    private func containerDeletion(_ operation: String, container: LCAppContainer,
                                   app: LCManagedApp) -> HostContainerDeletion {
        var fields = containerRequest(operation, value: container.id, for: app)
        fields["expectedExternal"] = container.isExternal == true
        guard let result = appSettings(fields), result["success"] == true else {
            return .refused
        }
        return result["cleanupPending"] == true ? .cleanupPending : .deleted
    }

    private func containerRequest(_ operation: String, value: Any, for app: LCManagedApp) -> [String: Any] {
        var fields: [String: Any] = [
            "operation": operation, "value": value, "expectedContainers": app.containers.map(\.id),
            "scope": app.id.scope == .private ? "private" : "shared",
            "directory": app.id.relativeBundleDirectory, "bundleIdentifier": app.bundleIdentifier
        ]
        if app.isLocked || app.isHidden {
            fields["expectedLocked"] = app.isLocked
            fields["expectedHidden"] = app.isHidden
        }
        return fields
    }

    private func invokeAppSettings(_ fields: [String: Any]) -> Data? {
        let selector = fields["expectedLocked"] == nil ? "lcManagerAppSettingsV1:" : "lcManagerProtectedAppSettingsV1:"
        return invoke(fields, using: selector) as? Data
    }

    private func appSettings(_ fields: [String: Any]) -> [String: Bool]? {
        guard let data = invokeAppSettings(fields), data.count <= 1024 else {
            return nil
        }
        return try? JSONDecoder().decode([String: Bool].self, from: data)
    }

    private func readContainerPreferences(_ fields: [String: Any]) -> HostContainerPreferences? {
        guard let data = invokeAppSettings(fields), data.count <= 8192 else { return nil }
        return try? JSONDecoder().decode(HostContainerPreferences.self, from: data)
    }

    private func workspace<Response: Decodable>(_ fields: [String: Any], as type: Response.Type) -> Response? {
        guard let data = invoke(fields, using: "lcManagerWorkspaceV1:") as? Data,
              data.count <= 1_000_000 else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func invoke(_ fields: [String: Any], using name: String) -> AnyObject? {
        guard let data = try? JSONSerialization.data(withJSONObject: fields) else { return nil }
        return invoke(data as NSData, using: name)
    }

    private func invoke(_ argument: AnyObject, using name: String) -> AnyObject? {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: name) else { return nil }
        typealias Handler = @convention(c) (AnyClass, Selector, AnyObject) -> Unmanaged<AnyObject>?
        let handle = unsafeBitCast(method_getImplementation(method), to: Handler.self)
        return handle(UserDefaults.self, selector, argument)?.takeUnretainedValue()
        #else
        return nil
        #endif
    }

    #if os(iOS)
    private func bridgeMethod(named name: String, resultType: String = "@",
                              argumentTypes: [String] = ["@"]) -> (Method, Selector)? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getClassMethod(UserDefaults.self, selector),
              method_getNumberOfArguments(method) == argumentTypes.count + 2 else { return nil }
        let result = method_copyReturnType(method)
        defer { free(result) }
        guard String(cString: result) == resultType else { return nil }
        for (index, type) in argumentTypes.enumerated() {
            let argument: UnsafeMutablePointer<CChar>? = method_copyArgumentType(method, UInt32(index + 2))
            guard let argument else { return nil }
            defer { free(argument) }
            guard String(cString: argument) == type else { return nil }
        }
        return (method, selector)
    }
    #endif
}
