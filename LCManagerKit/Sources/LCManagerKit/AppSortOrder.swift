import Foundation

public enum AppSortOrder: String, CaseIterable, Sendable {
    case defaultOrder
    case alphabetical
    case reverseAlphabetical
    case lastLaunched
    case installationDate
    case custom

    public static func customIdentifier(for app: LCManagedApp) -> String {
        "\(app.id.scope.rawValue)/\(app.id.relativeBundleDirectory)/\(app.bundleIdentifier)"
    }

    public func sort(_ apps: [LCManagedApp], customOrder: [String] = []) -> [LCManagedApp] {
        switch self {
        case .defaultOrder:
            return apps
        case .alphabetical:
            return apps.sorted(by: Self.ascending)
        case .reverseAlphabetical:
            return apps.sorted { Self.ascending($1, $0) }
        case .lastLaunched:
            return Self.newestFirst(apps, by: \.lastLaunched)
        case .installationDate:
            return Self.newestFirst(apps, by: \.installationDate)
        case .custom:
            let rank = Dictionary(zip(customOrder, customOrder.indices), uniquingKeysWith: { first, _ in first })
            return apps.sorted { left, right in
                let leftRank = rank[Self.customIdentifier(for: left)] ?? Int.max
                let rightRank = rank[Self.customIdentifier(for: right)] ?? Int.max
                return leftRank == rightRank ? Self.ascending(left, right) : leftRank < rightRank
            }
        }
    }

    private static func ascending(_ left: LCManagedApp, _ right: LCManagedApp) -> Bool {
        left.name.localizedStandardCompare(right.name) == .orderedAscending
    }

    private static func newestFirst(_ apps: [LCManagedApp],
                                    by date: KeyPath<LCManagedApp, Date?>) -> [LCManagedApp] {
        apps.sorted { left, right in
            guard let leftDate = left[keyPath: date] else { return false }
            guard let rightDate = right[keyPath: date] else { return true }
            return leftDate > rightDate
        }
    }
}
