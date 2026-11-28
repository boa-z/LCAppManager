import Foundation

enum LCStandaloneJITDebugger: String {
    case stik = "stikjit"
    case stos = "stosdebug"

    var schemeURL: URL? { URL(string: "\(rawValue)://") }

    func requestURL(hostIdentifier: String, appName: String, pid: Int, script: String?) -> URL? {
        guard !hostIdentifier.isEmpty, pid > 0 else { return nil }
        var components = URLComponents()
        components.scheme = rawValue
        var query: [URLQueryItem]
        switch self {
        case .stik:
            components.host = "enable-jit"
            query = [URLQueryItem(name: "bundle-id", value: hostIdentifier), URLQueryItem(name: "pid", value: String(pid))]
        case .stos:
            components.host = "enableJIT"
            query = [
                URLQueryItem(name: "bundleId", value: hostIdentifier),
                URLQueryItem(name: "appName", value: appName),
                URLQueryItem(name: "pid", value: String(pid)),
                URLQueryItem(name: "forcePID", value: "true")
            ]
        }
        if let script, !script.isEmpty {
            query.append(URLQueryItem(name: self == .stik ? "script-data" : "script", value: script))
        }
        components.queryItems = query
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
