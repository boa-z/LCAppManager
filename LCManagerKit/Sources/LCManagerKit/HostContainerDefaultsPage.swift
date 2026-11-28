import Foundation

public struct HostContainerDefaultsPage: Equatable, Sendable {
    public struct Row: Decodable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Decodable, Sendable {
            case group = "PSGroupSpecifier"
            case child = "PSChildPaneSpecifier"
            case text = "PSTextFieldSpecifier"
            case titleValue = "PSTitleValueSpecifier"
            case multiValue = "PSMultiValueSpecifier"
            case radioGroup = "PSRadioGroupSpecifier"
            case toggle = "PSToggleSwitchSpecifier"
            case slider = "PSSliderSpecifier"
        }

        public enum Value: Decodable, Equatable, Hashable, Sendable {
            case boolean(Bool)
            case integer(Int64)
            case number(Double)
            case string(String)

            public init(from decoder: Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let value = try? container.decode(Bool.self) { self = .boolean(value) }
                else if let value = try? container.decode(Int64.self) { self = .integer(value) }
                else if let value = try? container.decode(Double.self) { self = .number(value) }
                else { self = .string(try container.decode(String.self)) }
            }

            var bridgeValue: Any {
                switch self {
                case let .boolean(value): return value
                case let .integer(value): return value
                case let .number(value): return value
                case let .string(value): return value
                }
            }

            public var text: String? {
                if case let .string(value) = self { return value }
                return nil
            }

            public var numericValue: Double? {
                switch self {
                case let .integer(value): return Double(value)
                case let .number(value): return value
                default: return nil
                }
            }
        }

        public let id: Int
        public let type: Kind
        public let title: String
        public let key: String?
        public let file: String?
        public let footer: String?
        public let current: Value?
        public let fallback: Value?
        public let trueValue: Value?
        public let falseValue: Value?
        public let values: [Value]?
        public let titles: [String]?
        public let display: String?
        public let minimum: Double?
        public let maximum: Double?

        public var value: Value? { current ?? fallback }

        public var displayValue: String {
            if let value, let index = values?.firstIndex(of: value), let titles, titles.indices.contains(index) {
                return titles[index]
            }
            return display ?? ""
        }
    }

    public struct Group: Equatable, Identifiable, Sendable {
        public let id: Int
        public let header: String
        public let footer: String
        public fileprivate(set) var rows: [Row]
    }

    public let groups: [Group]

    static func decode(_ data: Data) -> Self? {
        guard data.count <= 1_000_000,
              let rows = try? JSONDecoder().decode([Row].self, from: data) else { return nil }
        var groups = [Group(id: -1, header: "", footer: "", rows: [])]
        for row in rows {
            if row.type == .group {
                groups.append(Group(id: row.id, header: row.title, footer: row.footer ?? "", rows: []))
            } else {
                groups[groups.count - 1].rows.append(row)
            }
        }
        if groups.first?.rows.isEmpty == true { groups.removeFirst() }
        return Self(groups: groups)
    }
}
