import Foundation
import Testing
@testable import LCManagerKit

struct WebsiteAssociationTests {
    @Test
    func resolvesLegacyAndModernRulesInDocumentOrder() throws {
        let data = Data("""
        {"applinks":{"details":[
          {"appID":"0123456789.com.example.legacy","paths":["NOT /videos/private/*","/videos/*"]},
          {"appIDs":["0123456789.com.example.modern","0123456789.com.example.legacy"],"components":[
            {"#":"web","exclude":true},
            {"/":"/videos/*","?":{"episode":"??"}}
          ]}
        ]}}
        """.utf8)
        let association = try JSONDecoder().decode(WebsiteAssociation.self, from: data)
        func apps(_ path: String) throws -> [String] {
            association.bundleIdentifiers(for: try #require(URL(string: "https://example.com" + path)))
        }

        try #expect(apps("/videos/demo?episode=25") == ["com.example.legacy", "com.example.modern"])
        try #expect(apps("/videos/private/demo?episode=25") == ["com.example.modern", "com.example.legacy"])
        try #expect(apps("/videos/private/demo?episode=25#web").isEmpty)
        try #expect(apps("/videos/demo?episode=5") == ["com.example.legacy"])
        try #expect(apps("/about").isEmpty)
    }
}
