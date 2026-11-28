import Foundation
import Testing
@testable import LCManagerKit

struct SourceCatalogTests {
    @Test
    func restoresValidatedCatalogsAndRemovesOnlyTheRequestedSource() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try SourceClient.url(from: "https://example.com/catalog?feed=one")
        let second = try SourceClient.url(from: "https://example.com/catalog?feed=two")
        let cache = SourceCatalogCache(directory: directory)
        cache.store(Data(#"{"name":"First","apps":[]}"#.utf8), for: first)
        cache.store(Data(#"{"name":"Second","apps":[]}"#.utf8), for: second)

        let reopened = SourceCatalogCache(directory: directory)
        #expect(reopened.catalog(for: first)?.name == "First")
        #expect(reopened.catalog(for: second)?.name == "Second")
        cache.store(Data(repeating: 0, count: SourceClient.catalogLimit + 1), for: second)
        #expect(reopened.catalog(for: second)?.name == "Second")
        reopened.remove(first)
        #expect(cache.catalog(for: first) == nil)
        #expect(cache.catalog(for: second)?.name == "Second")
        cache.store(Data("{}".utf8), for: second)
        #expect(reopened.catalog(for: second) == nil)
    }

    @Test
    func decodesCurrentAndLegacyVersions() throws {
        let data = Data("""
        {
          "name": "Example Source",
          "subtitle": "Example releases",
          "iconURL": "https://example.com/source.png",
          "apps": [
            {"name":"Reader","bundleIdentifier":"example.reader","developerName":"The Studio",
             "subtitle":"Read on the go","iconURL":"https://example.com/icon.png","beta":true,"versions":[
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
        #expect(catalog.subtitle == "Example releases")
        #expect(catalog.iconURL?.lastPathComponent == "source.png")
        #expect(catalog.apps(matching: "on the go").first?.id == reader.id)
        #expect(reader.iconURL?.lastPathComponent == "icon.png")
        #expect(reader.isBeta)
        #expect(reader.versions.map(\.version) == ["2.0", "1.0"])
        #expect(reader.versions.first?.httpsDownloadURL?.host == "example.com")
        #expect(reader.versions.last?.httpsDownloadURL == nil)
        let legacy = try #require(catalog.apps(matching: "example.notes").first?.versions.first)
        #expect(legacy.version == "1.4")
        #expect(legacy.date == "2026-01-01")
        #expect(legacy.localizedDescription == "Legacy release")
        #expect(legacy.httpsDownloadURL?.lastPathComponent == "notes.ipa")
    }

    @Test
    func resolvesRelativeLinksAgainstTheFinalResponseURLAfterCacheReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let subscription = try SourceClient.url(from: "https://example.com/redirect")
        let response = try SourceClient.url(from: "https://cdn.example.net/feeds/ios/catalog.json?build=5")
        let data = Data("""
        {
          "name":"Relative Source",
          "iconURL":"../image.png",
          "apps":[
            {"name":"Reader","bundleIdentifier":"example.reader","iconURL":"//assets.example.net/icon.png",
             "versions":[
              {"version":"2.0","downloadURL":"../releases/reader%2Fstable.ipa?build=20"},
              {"version":"1.0","downloadURL":"http://example.com/reader.ipa"},
              {"version":"0.9","downloadURL":"//user:pass@example.com/reader.ipa"}
             ]},
            {"name":"Notes","bundleIdentifier":"example.notes","versions":[],"version":"1.4",
             "downloadURL":"/downloads/notes.ipa"}
          ]
        }
        """.utf8)
        let cache = SourceCatalogCache(directory: directory)
        cache.store(data, for: subscription)
        #expect(cache.catalog(for: subscription)?.apps.first?.versions.first?.httpsDownloadURL == nil)
        cache.store(data, for: subscription, responseURL: response)
        let reopened = try #require(SourceCatalogCache(directory: directory).catalog(for: subscription))
        #expect(reopened.iconURL?.absoluteString == "https://cdn.example.net/feeds/image.png")
        let reader = try #require(reopened.apps.first)
        #expect(reader.iconURL?.absoluteString == "https://assets.example.net/icon.png")
        #expect(reader.versions.first?.httpsDownloadURL?.absoluteString ==
                "https://cdn.example.net/feeds/releases/reader%2Fstable.ipa?build=20")
        #expect(reader.versions.dropFirst().allSatisfy { $0.httpsDownloadURL == nil })
        let legacy = try #require(reopened.apps.last?.versions.first)
        #expect(legacy.httpsDownloadURL?.absoluteString == "https://cdn.example.net/downloads/notes.ipa")
    }

    @Test(arguments: [
        "{}",
        #"{"name":"Example","apps":[{"name":"First","bundleIdentifier":"same"},{"name":"Second","bundleIdentifier":"same"}]}"#,
        #"{"name":"Example","apps":[{"name":"App","bundleIdentifier":""}]}"#
    ])
    func rejectsInvalidCatalogs(json: String) {
        #expect(throws: SourceError.invalidCatalog) {
            try SourceCatalog.decode(Data(json.utf8))
        }
    }

    @Test
    func browsesValidRecordsAndFindsTheFirstInstallableRelease() throws {
        let catalog = try SourceCatalog.decode(Data("""
        {"name":"Example","apps":[
          {"bundleIdentifier":"missing.name"},
          {"name":"Reader","bundleIdentifier":"example.reader","developerName":17,"versions":[
            {"downloadURL":"https://example.com/missing-version.ipa"},
            {"version":"4","size":-1},
            {"version":"3","downloadURL":"file:///reader.ipa"},
            {"version":"2","downloadURL":"https://example.com/reader.ipa"}
          ]},
          {"name":"Unreleased","bundleIdentifier":"example.unreleased"}
        ]}
        """.utf8))
        #expect(catalog.apps.map(\.id) == ["example.reader", "example.unreleased"])
        let reader = try #require(catalog.apps.first)
        #expect(reader.developerName == nil)
        #expect(reader.versions.map(\.version) == ["3", "2"])
        #expect(reader.installableRelease?.version == "2")
        #expect(try SourceCatalog.decode(Data(#"{"name":"Empty Source"}"#.utf8)).apps.isEmpty)
    }

    @Test
    func normalizesSourceURLAndRejectsUnsupportedInput() throws {
        #expect(try SourceClient.url(from: " HTTPS://EXAMPLE.COM:443#apps ").absoluteString == "https://example.com/")
        #expect(try SourceClient.url(from: "https://example.com/a%2Fb?q=1").absoluteString == "https://example.com/a%2Fb?q=1")
        for invalid in ["http://example.com", "https://", "https://user:pass@example.com", "file:///source.json"] {
            #expect(throws: SourceError.invalidURL) { try SourceClient.url(from: invalid) }
        }
    }

    @Test
    func expandsOnlyUserEnteredSourceAddresses() throws {
        #expect(try SourceClient.subscriptionURL(from: " EXAMPLE.COM/feed?build=2 ").absoluteString ==
                "https://example.com/feed?build=2")
        #expect(throws: SourceError.invalidURL) { try SourceClient.url(from: "example.com/feed") }
        for invalid in ["", "http://example.com", "/source.json", "file:///source.json", "user:pass@example.com", "two words"] {
            #expect(throws: SourceError.invalidURL) { try SourceClient.subscriptionURL(from: invalid) }
        }
    }
}
