import Foundation

#if os(iOS)
import ObjectiveC
#endif

enum RuntimeCatalogProvider {
    static func read() -> Data? {
        #if os(iOS)
        let selector = NSSelectorFromString("lcVisibleAppCatalogV1")
        guard let method = class_getClassMethod(UserDefaults.self, selector),
              method_getNumberOfArguments(method) == 2 else { return nil }
        let returnType: UnsafeMutablePointer<CChar>? = method_copyReturnType(method)
        defer { free(returnType) }
        guard let returnType, String(cString: returnType) == "@" else { return nil }
        typealias Getter = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
        let getter = unsafeBitCast(method_getImplementation(method), to: Getter.self)
        guard let data = getter(UserDefaults.self, selector)?.takeUnretainedValue() as? NSData,
              data.length <= VisibleAppCatalog.maximumBytes else { return nil }
        return data as Data
        #else
        return nil
        #endif
    }
}
