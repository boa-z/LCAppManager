import Foundation
import Testing
@testable import LCManagerKit

@Suite
struct IPAInstallRequestTests {
    @Test
    func recognizesDirectArchivesAndManifestLinks() throws {
        let archive = try #require(URL(string: "https://example.com/releases/download?asset=1"))
        let manifest = try #require(URL(string: "https://example.com/install.PLIST?token=one%26two"))
        #expect(try IPAInstallRequest(archive.absoluteString) == .archive(archive))
        #expect(try IPAInstallRequest(manifest.absoluteString) == .manifest(manifest))

        var link = URLComponents()
        link.scheme = "itms-services"
        link.host = ""
        link.queryItems = [.init(name: "action", value: "download-manifest"),
                           .init(name: "url", value: manifest.absoluteString)]
        #expect(try IPAInstallRequest(try #require(link.string)) == .manifest(manifest))
    }

    @Test
    func rejectsInsecureOrAmbiguousManifestLinks() {
        for address in [
            "http://example.com/app.ipa",
            "https://user:secret@example.com/app.ipa",
            "itms-services://?action=lookup&url=https://example.com/install.plist",
            "itms-services://?action=download-manifest&url=http://example.com/install.plist",
            "itms-services://?action=download-manifest&url=https://example.com/a&url=https://example.com/b"
        ] {
            #expect(throws: IPAInstallError.invalidAddress) { try IPAInstallRequest(address) }
        }
    }

    @Test
    func selectsTheSoftwarePackageAndValidatesItsURL() throws {
        let packageURL = try #require(URL(string: "https://example.com/package.tipa"))
        #expect(try IPAInstallRequest.archiveURL(fromManifest: manifest(packageURL.absoluteString)) == packageURL)
        #expect(throws: IPAInstallError.invalidManifest) {
            try IPAInstallRequest.archiveURL(fromManifest: manifest("file:///private/package.ipa"))
        }
        #expect(throws: IPAInstallError.invalidManifest) {
            try IPAInstallRequest.archiveURL(fromManifest: Data("not a plist".utf8))
        }
    }

    private func manifest(_ package: String) throws -> Data {
        let plist = ["items": [["assets": [
            ["kind": "display-image", "url": "https://example.com/app.png"],
            ["kind": "software-package", "url": package]
        ]]]]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    }
}
