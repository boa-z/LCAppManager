import Foundation

#if os(iOS)
import ObjectiveC
#endif

public struct HostActionClient: Sendable {
    public init() {}

    public var isAvailable: Bool {
        #if os(iOS)
        return bridgeMethod != nil
        #else
        return false
        #endif
    }

    public func requestLaunch(of app: LCManagedApp) -> Bool {
        request([
            "kind": "launch", "scope": app.id.scope == .private ? "private" : "shared",
            "directory": app.id.relativeBundleDirectory, "bundleIdentifier": app.bundleIdentifier
        ])
    }

    public func requestInstall(from url: URL) -> Bool {
        guard let url = try? SourceClient.url(from: url.absoluteString) else { return false }
        return request(["kind": "install", "url": url.absoluteString])
    }

    private func request(_ fields: [String: String]) -> Bool {
        #if os(iOS)
        guard let (method, selector) = bridgeMethod,
              let data = try? JSONSerialization.data(withJSONObject: fields) else { return false }
        typealias Queue = @convention(c) (AnyClass, Selector, AnyObject) -> Unmanaged<AnyObject>?
        let queue = unsafeBitCast(method_getImplementation(method), to: Queue.self)
        return (queue(UserDefaults.self, selector, data as NSData)?.takeUnretainedValue() as? NSNumber)?.boolValue == true
        #else
        return false
        #endif
    }

    #if os(iOS)
    private var bridgeMethod: (Method, Selector)? {
        let selector = NSSelectorFromString("lcQueueManagerRequestV1:")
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
