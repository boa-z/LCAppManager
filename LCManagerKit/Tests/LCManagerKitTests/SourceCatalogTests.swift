import Foundation
import Testing
@testable import LCManagerKit

struct SourceCatalogTests {
    @Test
    func decodesCurrentAndLegacyVersions() throws {
        let data = Data("""
        {
          "name": "Example Source",
          "apps": [
            {"name":"Reader","bundleIdentifier":"example.reader","developerName":"The Studio","versions":[
              {"version":"2.0","buildVersion":"20","downloadURL":"https://example.com/latest.ipa",
               "size":1000,"minOSVersion":"15.0","localizedDescription":"New release"},
              {"version":"1.0","downloadURL":"file:///private/reader.ipa"}
            ]},
            {"name":"Notes","bundleIdentifier":"example.notes","version":"1.4","versionDate":"2026-01-01",
             "versionDescription":"Legacy release","downloadURL":"https://example.com/notes.ipa"}
          ]
        }
        """.utf8)
        let catalog = try SourceCatalog.decode(data)
        let reader = try #require(catalog.apps(matching: " STUDIO ").first)
        #expect(catalog.name == "Example Source")
        #expect(reader.versions.map(\.version) == ["2.0", "1.0"])
        #expect(reader.versions.first?.httpsDownloadURL?.host == "example.com")
        #expect(reader.versions.last?.httpsDownloadURL == nil)
        let legacy = try #require(catalog.apps(matching: "example.notes").first?.versions.first)
        #expect(legacy.version == "1.4")
        #expect(legacy.date == "2026-01-01")
        #expect(legacy.localizedDescription == "Legacy release")
        #expect(legacy.httpsDownloadURL?.lastPathComponent == "notes.ipa")
    }

    @Test(arguments: [
        "{}",
        #"{"name":"Example","apps":[{"name":"First","bundleIdentifier":"same"},{"name":"Second","bundleIdentifier":"same"}]}"#,
        #"{"name":"Example","apps":[{"name":"App","bundleIdentifier":"app","versions":[{"version":"1","size":-1}]}]}"#
    ])
    func rejectsInvalidCatalogs(json: String) {
        #expect(throws: SourceError.invalidCatalog) {
            try SourceCatalog.decode(Data(json.utf8))
        }
    }

    @Test
    func normalizesSourceURLAndRejectsUnsupportedInput() throws {
        #expect(try SourceClient.url(from: " HTTPS://EXAMPLE.COM:443#apps ").absoluteString == "https://example.com/")
        #expect(try SourceClient.url(from: "https://example.com/a%2Fb?q=1").absoluteString == "https://example.com/a%2Fb?q=1")
        for invalid in ["http://example.com", "https://", "https://user:pass@example.com", "file:///source.json"] {
            #expect(throws: SourceError.invalidURL) { try SourceClient.url(from: invalid) }
        }
    }
}
