import Foundation

struct SourceSubscription: Codable, Identifiable {
    var id: URL { url }
    let url: URL
    let name: String
}
