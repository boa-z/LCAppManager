import Foundation

public enum SourceError: LocalizedError, Equatable {
    case invalidURL
    case duplicateURL
    case invalidResponse
    case httpStatus(Int)
    case catalogTooLarge
    case invalidCatalog
    case sourceListTooLarge
    case invalidSourceListEncoding
    case hostSubscriptionsUnavailable

    public var errorDescription: String? {
        switch self {
        case .invalidURL: String(localized: "Enter a valid HTTPS source URL without embedded credentials.")
        case .duplicateURL: String(localized: "This source is already in your list.")
        case .invalidResponse: String(localized: "The server did not return a valid HTTPS response.")
        case .httpStatus(let status): String(localized: "The source server returned HTTP \(status).")
        case .catalogTooLarge: String(localized: "The source catalog exceeds the 5 MB limit.")
        case .invalidCatalog: String(localized: "The source contains invalid or duplicate catalog entries.")
        case .sourceListTooLarge: String(localized: "The source URL list exceeds the 1 MB limit.")
        case .invalidSourceListEncoding: String(localized: "The source URL list must be UTF-8 text.")
        case .hostSubscriptionsUnavailable: String(localized: "LiveContainer could not read or update its source subscriptions.")
        }
    }
}
