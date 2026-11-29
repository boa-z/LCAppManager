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

    static func nativeIdentifier(for app: LCManagedApp) -> String {
        "\(app.bundleIdentifier):\(app.id.relativeBundleDirectory)"
    }

    var nativeValue: String {
        switch self {
        case .defaultOrder: "default"
        case .reverseAlphabetical: "reverse_alphabetical"
        case .lastLaunched: "last_launched"
        default: rawValue
        }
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

public struct HostAppSort: Equatable, Sendable {
    public let mode: AppSortOrder
    let order: [String]

    public func sort(_ apps: [LCManagedApp], mode: AppSortOrder? = nil) -> [LCManagedApp] {
        let mode = mode ?? self.mode
        guard mode == .custom else { return mode.sort(apps) }
        var matches = Dictionary(grouping: apps, by: AppSortOrder.nativeIdentifier(for:))
        var ranked: [LCManagedApp] = []
        for identifier in order {
            guard let app = matches[identifier]?.first else { continue }
            ranked.append(app)
            matches[identifier]?.removeFirst()
        }
        let rankedIDs = Set(ranked.map(\.id))
        return ranked + AppSortOrder.alphabetical.sort(apps.filter { !rankedIDs.contains($0.id) })
    }
}
