import Foundation

struct WebsiteAssociation: Decodable, Sendable {
    static let maximumBytes = 128 * 1024

    let applinks: AppLinks?

    struct AppLinks: Decodable, Sendable {
        let details: [Detail]?
    }

    struct Detail: Decodable, Sendable {
        let appID: String?
        let appIDs: [String]?
        let paths: [String]?
        let components: [Component]?

        func includes(_ url: URLComponents) -> Bool {
            if let components {
                return components.first { $0.matches(url) }.map { $0.exclude != true } ?? false
            }
            for rule in paths ?? [] {
                let excludes = rule.hasPrefix("NOT ")
                if WebsiteAssociation.matches(url.percentEncodedPath, pattern: excludes ? String(rule.dropFirst(4)) : rule) {
                    return !excludes
                }
            }
            return false
        }
    }

    struct Component: Decodable, Sendable {
        let path: String?
        let fragment: String?
        let query: [String: String]?
        let exclude: Bool?

        enum CodingKeys: String, CodingKey {
            case path = "/"
            case fragment = "#"
            case query = "?"
            case exclude
        }

        func matches(_ url: URLComponents) -> Bool {
            if let path, !WebsiteAssociation.matches(url.path, pattern: path) { return false }
            if let fragment, !WebsiteAssociation.matches(url.fragment ?? "", pattern: fragment) { return false }
            if let query {
                let items = url.queryItems ?? []
                for (name, pattern) in query {
                    guard items.contains(where: { $0.name == name && WebsiteAssociation.matches($0.value ?? "", pattern: pattern) }) else {
                        return false
                    }
                }
            }
            return true
        }
    }

    func bundleIdentifiers(for url: URL) -> [String] {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return [] }
        var identifiers: [String] = []
        for detail in applinks?.details ?? [] where detail.includes(parts) {
            let names = (detail.appID.map { [$0] } ?? []) + (detail.appIDs ?? [])
            for name in names {
                guard let dot = name.firstIndex(of: "."), name.distance(from: name.startIndex, to: dot) == 10 else { continue }
                let identifier = String(name[name.index(after: dot)...])
                guard !identifier.isEmpty, identifier.utf8.count <= 255,
                      !identifiers.contains(identifier) else { continue }
                identifiers.append(identifier)
                if identifiers.count == 12 { return identifiers }
            }
        }
        return identifiers
    }

    private static func matches(_ value: String, pattern: String) -> Bool {
        var valueIndex = value.startIndex
        var patternIndex = pattern.startIndex
        var wildcard: (resumeAt: String.Index, consumedThrough: String.Index)?
        while valueIndex < value.endIndex {
            if patternIndex < pattern.endIndex, pattern[patternIndex] == "*" {
                pattern.formIndex(after: &patternIndex)
                wildcard = (patternIndex, valueIndex)
            } else if patternIndex < pattern.endIndex,
                      pattern[patternIndex] == "?" || pattern[patternIndex] == value[valueIndex] {
                pattern.formIndex(after: &patternIndex)
                value.formIndex(after: &valueIndex)
            } else if let previous = wildcard {
                valueIndex = value.index(after: previous.consumedThrough)
                patternIndex = previous.resumeAt
                wildcard = (patternIndex, valueIndex)
            } else {
                return false
            }
        }
        while patternIndex < pattern.endIndex, pattern[patternIndex] == "*" {
            pattern.formIndex(after: &patternIndex)
        }
        return patternIndex == pattern.endIndex
    }
}
