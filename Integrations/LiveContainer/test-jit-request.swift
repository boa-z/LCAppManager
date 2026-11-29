import Foundation

@main
struct JITRequestTest {
    static func main() throws {
        let script = #"t("a+b & #? = %")"#
        let appName = "JIT & 范例 + Test"
        let host = "com.example.LiveContainer"
        for debugger in [LCStandaloneJITDebugger.stik, .stos] {
            let url = debugger.requestURL(hostIdentifier: host, appName: appName, pid: 71, script: script)
            guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                fatalError("Expected a valid debugger route")
            }
            let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })
            precondition(url.scheme == debugger.rawValue && query["pid"] == "71")
            precondition(components.percentEncodedQuery?.contains("+") == false)
            if debugger == .stik {
                precondition(url.host == "enable-jit" && query["bundle-id"] == host && query["script-data"] == script)
            } else {
                precondition(url.host == "enableJIT" && query["bundleId"] == host && query["script"] == script &&
                             query["appName"] == appName && query["forcePID"] == "true")
            }
            precondition(debugger.requestURL(hostIdentifier: host, appName: appName, pid: 0, script: nil) == nil)
            precondition(debugger.requestURL(hostIdentifier: "", appName: appName, pid: 71, script: nil) == nil)
            guard let classic = debugger.requestURL(hostIdentifier: host, appName: appName, script: script),
                  let classicComponents = URLComponents(url: classic, resolvingAgainstBaseURL: false) else {
                fatalError("Expected a valid classic debugger route")
            }
            let classicQuery = Dictionary(uniqueKeysWithValues: (classicComponents.queryItems ?? []).map { ($0.name, $0.value) })
            precondition(classicQuery["pid"] == nil && classicQuery["forcePID"] == nil)
            precondition(query["relaunchApp"] == nil && classicQuery["relaunchApp"] == nil)
            precondition(classicQuery[debugger == .stik ? "bundle-id" : "bundleId"] == host)
            precondition(classicQuery[debugger == .stik ? "script-data" : "script"] == script)
            precondition(classicComponents.percentEncodedQuery?.contains("+") == false)

            let guest = debugger.requestURL(hostIdentifier: host, appName: appName, pid: 71, script: script,
                                            inContainer: true)
            guard let guest, let guestComponents = URLComponents(url: guest, resolvingAgainstBaseURL: false) else {
                fatalError("Expected a valid debugger Guest route")
            }
            let guestQuery = Dictionary(uniqueKeysWithValues: (guestComponents.queryItems ?? []).map { ($0.name, $0.value) })
            precondition(guestQuery["pid"] == "71")
            precondition(guestQuery["relaunchApp"] == (debugger == .stos ? "false" : nil))
            precondition(guestQuery[debugger == .stik ? "script-data" : "script"] == script)
            precondition(debugger.requestURL(hostIdentifier: host, appName: appName, script: script,
                                             inContainer: true) == nil)
        }
    }
}
