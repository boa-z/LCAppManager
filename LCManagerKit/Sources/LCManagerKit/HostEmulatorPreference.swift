import Foundation

public struct HostEmulatorPreference: Decodable, Sendable {
    public struct Choice: Decodable, Identifiable, Sendable {
        public let id: String
        public let name: String
    }

    public let selected: String
    public let choices: [Choice]

    static func decode(_ data: Data) -> Self? {
        guard data.count <= 262_144, let result = try? JSONDecoder().decode(Self.self, from: data),
              result.choices.count <= 128,
              Set(result.choices.map(\.id)).count == result.choices.count,
              result.selected.isEmpty || result.selected == "unavailable" || result.choices.contains(where: { $0.id == result.selected }),
              result.choices.allSatisfy({ isBundleDirectory($0.id) && !$0.name.isEmpty }) else { return nil }
        return result
    }

    private static func isBundleDirectory(_ value: String) -> Bool {
        LCAppID(scope: .private, relativeBundleDirectory: value) != nil
    }
}
