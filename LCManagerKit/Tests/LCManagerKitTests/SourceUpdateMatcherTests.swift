import Foundation
import Testing
@testable import LCManagerKit

struct SourceUpdateMatcherTests {
    @Test
    func comparesNumericReleasesForTheExactBundleIdentifier() throws {
        let catalog = try SourceCatalog.decode(Data("""
        {"name":"Example","apps":[{"name":"Reader","bundleIdentifier":"example.reader","versions":[
          {"version":"4.0-beta"},{"version":"1.2.0"},{"version":"1.9"},{"version":"1.10"}
        ]}]}
        """.utf8))
        let source = try #require(catalog.apps.first)
        let id = try #require(LCAppID(scope: .private, relativeBundleDirectory: "Reader.app"))
        func installed(_ version: String, identifier: String = "example.reader") -> LCManagedApp {
            LCManagedApp(id: id, name: "Reader", bundleIdentifier: identifier, version: version)
        }
        #expect(SourceUpdateMatcher.newerRelease(for: installed("1.2"), in: source)?.version == "1.10")
        #expect(SourceUpdateMatcher.newerRelease(for: installed("1.10.0"), in: source) == nil)
        #expect(SourceUpdateMatcher.newerRelease(for: installed("1.2-dev"), in: source) == nil)
        #expect(SourceUpdateMatcher.newerRelease(for: installed("1.2", identifier: "other.reader"), in: source) == nil)
    }
}
