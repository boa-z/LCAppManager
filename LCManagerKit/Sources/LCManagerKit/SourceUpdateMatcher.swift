import Foundation

public enum SourceUpdateMatcher {
    public static func newerRelease(for installed: LCManagedApp, in source: SourceApp) -> SourceVersion? {
        guard installed.bundleIdentifier == source.bundleIdentifier,
              let current = components(of: installed.version) else { return nil }

        return source.versions
            .compactMap { release -> (SourceVersion, [UInt64])? in
                guard let candidate = components(of: release.version), compare(current, candidate) else {
                    return nil
                }
                return (release, candidate)
            }
            .max { compare($0.1, $1.1) }?.0
    }

    private static func components(of version: String) -> [UInt64]? {
        let parts = version.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        let digits = UInt8(ascii: "0")...UInt8(ascii: "9")
        var result: [UInt64] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(digits.contains),
                  let number = UInt64(String(decoding: part, as: UTF8.self)) else { return nil }
            result.append(number)
        }
        while result.last == 0 {
            result.removeLast()
        }
        return result
    }

    private static func compare(_ lhs: [UInt64], _ rhs: [UInt64]) -> Bool {
        lhs.lexicographicallyPrecedes(rhs)
    }
}
