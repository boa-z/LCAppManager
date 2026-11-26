import Foundation

#if os(iOS)
import Darwin
import ObjectiveC
#endif

public struct LiveContainerProbe: Sendable {
    public init() {}

    func inspect() -> HostDiagnostics {
        #if os(iOS)
        let defaults = class_getClassMethod(UserDefaults.self, NSSelectorFromString("lcUserDefaults")) != nil
        let sharedDefaults = class_getClassMethod(UserDefaults.self, NSSelectorFromString("lcSharedDefaults")) != nil
        let selector = NSSelectorFromString("lcAppGroupPath")
        let method = class_getClassMethod(UserDefaults.self, selector)
        let home = getenv("LC_HOME_PATH").flatMap { String(validatingCString: $0) }
        var group: String?
        if defaults, let method, method_getNumberOfArguments(method) == 2 {
            let returnType: UnsafeMutablePointer<CChar>? = method_copyReturnType(method)
            defer { free(returnType) }
            if let returnType, String(cString: returnType) == "@" {
                typealias Getter = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
                let getter = unsafeBitCast(method_getImplementation(method), to: Getter.self)
                group = getter(UserDefaults.self, selector)?.takeUnretainedValue() as? String
            }
        }
        return Self.diagnose(home: home, group: group, hasDefaults: defaults,
                             hasSharedDefaults: sharedDefaults, hasGroupPath: method != nil)
        #else
        return Self.diagnose(home: nil, group: nil, hasDefaults: false,
                             hasSharedDefaults: false, hasGroupPath: false)
        #endif
    }

    static func diagnose(
        home: String?, group: String?, hasDefaults: Bool, hasSharedDefaults: Bool, hasGroupPath: Bool
    ) -> HostDiagnostics {
        let privateRoot = hasDefaults ? validate(home, intermediate: "Documents") : (.unavailable, nil)
        let sharedRoot = hasDefaults && hasGroupPath ? validate(group, intermediate: "LiveContainer") : (.unavailable, nil)
        var sharedState = sharedRoot.0
        if let privateURL = privateRoot.1, let sharedURL = sharedRoot.1, privateURL == sharedURL {
            sharedState = .aliasesPrivate
        }
        return HostDiagnostics(
            hasHomeHint: home != nil, hasDefaultsSelector: hasDefaults,
            hasSharedDefaultsSelector: hasSharedDefaults, hasGroupPathSelector: hasGroupPath,
            privateRoot: privateRoot.0, sharedRoot: sharedState
        )
    }

    private static func validate(_ path: String?, intermediate: String) -> (HostDiagnostics.Root, URL?) {
        guard let path else { return (.unavailable, nil) }
        let components = path.split(separator: "/")
        guard path.hasPrefix("/"), !components.isEmpty,
              !components.contains("."), !components.contains(".."), !path.contains("\0") else {
            return (.rejected, nil)
        }

        let base = URL(fileURLWithPath: path, isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        let candidate = base.appendingPathComponent(intermediate, isDirectory: true)
            .appendingPathComponent("Applications", isDirectory: true)
        let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.pathComponents.starts(with: base.pathComponents),
              resolved.pathComponents.count > base.pathComponents.count else { return (.rejected, nil) }
        do {
            let values = try resolved.resourceValues(forKeys: [.isDirectoryKey])
            guard values.isDirectory == true else { return (.rejected, nil) }
            return (.directory, resolved)
        } catch {
            return (.unavailable, nil)
        }
    }
}
