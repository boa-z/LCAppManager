import Foundation

public enum SourceError: LocalizedError, Equatable {
    case invalidURL
    case duplicateURL
    case invalidResponse
    case httpStatus(Int)
    case catalogTooLarge
    case invalidCatalog

    public var errorDescription: String? {
        switch self {
        case .invalidURL: String(localized: "Enter a valid HTTPS source URL without embedded credentials.")
        case .duplicateURL: String(localized: "This source is already in your list.")
        case .invalidResponse: String(localized: "The server did not return a valid HTTPS response.")
        case .httpStatus(let status): String(localized: "The source server returned HTTP \(status).")
        case .catalogTooLarge: String(localized: "The source catalog exceeds the 5 MB limit.")
        case .invalidCatalog: String(localized: "The source contains invalid or duplicate catalog entries.")
        }
    }
}
