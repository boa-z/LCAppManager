import Foundation

enum LCStandaloneJITDebugger: String {
    case stik = "stikjit"
    case stos = "stosdebug"

    var schemeURL: URL? { URL(string: "\(rawValue)://") }

    func requestURL(hostIdentifier: String, appName: String?, pid: Int? = nil, script: String?,
                    inContainer: Bool = false) -> URL? {
        guard !hostIdentifier.isEmpty, pid.map({ $0 > 0 }) != false, !inContainer || pid != nil else { return nil }
        var components = URLComponents()
        components.scheme = rawValue
        var query: [URLQueryItem]
        switch self {
        case .stik:
            components.host = "enable-jit"
            query = [URLQueryItem(name: "bundle-id", value: hostIdentifier)]
        case .stos:
            guard let appName else { return nil }
            components.host = "enableJIT"
            query = [
                URLQueryItem(name: "bundleId", value: hostIdentifier),
                URLQueryItem(name: "appName", value: appName)
            ]
        }
        if let pid {
            query.append(URLQueryItem(name: "pid", value: String(pid)))
            if self == .stos {
                query.append(URLQueryItem(name: "forcePID", value: "true"))
                if inContainer { query.append(URLQueryItem(name: "relaunchApp", value: "false")) }
            }
        }
        if let script, !script.isEmpty {
            query.append(URLQueryItem(name: self == .stik ? "script-data" : "script", value: script))
        }
        components.queryItems = query
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }
}
