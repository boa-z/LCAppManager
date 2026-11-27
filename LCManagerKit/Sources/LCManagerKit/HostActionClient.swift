import Foundation

#if os(iOS)
import ObjectiveC
#endif

public struct HostActionClient: Sendable {
    public init() {}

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

    @MainActor
    public func switchGuest(to app: LCManagedApp) -> Bool {
        request([
            "scope": app.id.scope == .private ? "private" : "shared",
            "directory": app.id.relativeBundleDirectory, "bundleIdentifier": app.bundleIdentifier
        ], using: "lcSwitchManagerGuestV1:")
    }

    public func requestInstall(from url: URL) -> Bool {
        guard let url = try? SourceClient.url(from: url.absoluteString) else { return false }
        return request(["kind": "install", "url": url.absoluteString], using: "lcQueueManagerRequestV1:")
    }

    private func request(_ fields: [String: String], using name: String) -> Bool {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod(named: name),
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return false }
        typealias Handler = @convention(c) (AnyClass, Selector, AnyObject) -> Unmanaged<AnyObject>?
        let handle = unsafeBitCast(method_getImplementation(method), to: Handler.self)
        return (handle(UserDefaults.self, selector, data as NSData)?.takeUnretainedValue() as? NSNumber)?.boolValue == true
        #else
        return false
        #endif
    }

    #if os(iOS)
    private func bridgeMethod(named name: String) -> (Method, Selector)? {
        let selector = NSSelectorFromString(name)
        guard let method = class_getClassMethod(UserDefaults.self, selector),
              method_getNumberOfArguments(method) == 3 else { return nil }
        let result: UnsafeMutablePointer<CChar>? = method_copyReturnType(method)
        let argument: UnsafeMutablePointer<CChar>? = method_copyArgumentType(method, 2)
        defer {
            free(result)
            free(argument)
        }
        guard let result, let argument,
              String(cString: result) == "@", String(cString: argument) == "@" else { return nil }
        return (method, selector)
    }
    #endif
}
