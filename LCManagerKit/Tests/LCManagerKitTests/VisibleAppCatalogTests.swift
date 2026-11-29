import Foundation
import Testing
@testable import LCManagerKit

struct VisibleAppCatalogTests {
    @Test
    func advertisesReadOnlyCapabilityForValidCatalog() async throws {
        let data = Data("""
        {"version":1,"apps":[
          {"scope":"shared","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"2"},
          {"scope":"private","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"1"}
        ]}
        """.utf8)
        let snapshot = await AppRepository(host: LiveContainerHostClient(readCatalog: { data })).refresh()
        #expect(snapshot.host.connection == .connected)
        #expect(snapshot.host.capabilities == [.listApps])
        #expect(snapshot.error == nil)
        #expect(Set(snapshot.apps.map(\.id.scope)) == [.shared, .private])
    }

    @Test
    func ordersVisibleCopiesUsingCatalogDatesAndScopedCustomOrder() throws {
        let data = Data("""
        {"version":1,"apps":[
          {"scope":"shared","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"2","lastLaunched":1700000100},
          {"scope":"private","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"1","lastLaunched":1700000200,"installationDate":1700000000},
          {"scope":"private","directory":"Notes.app","name":"Notes","bundleIdentifier":"test.notes","version":"1"}
        ]}
        """.utf8)
        let apps = try VisibleAppCatalog.decode(data)
        let sharedReader = try #require(apps.first { $0.id.scope == .shared })
        let privateReader = try #require(apps.first { $0.id.scope == .private && $0.name == "Reader" })
        let notes = try #require(apps.first { $0.name == "Notes" })
        #expect(privateReader.lastLaunched == Date(timeIntervalSince1970: 1700000200))
        #expect(sharedReader.installationDate == nil)
        #expect(AppSortOrder.defaultOrder.sort(apps) == [sharedReader, privateReader, notes])
        #expect(AppSortOrder.alphabetical.sort(apps) == [notes, sharedReader, privateReader])
        #expect(AppSortOrder.reverseAlphabetical.sort(apps) == [sharedReader, privateReader, notes])
        #expect(AppSortOrder.lastLaunched.sort(apps) == [privateReader, sharedReader, notes])
        #expect(AppSortOrder.installationDate.sort(apps) == [privateReader, sharedReader, notes])
        let privateKey = AppSortOrder.customIdentifier(for: privateReader)
        #expect(AppSortOrder.custom.sort(apps, customOrder: [privateKey, "removed", privateKey])
                == [privateReader, notes, sharedReader])
        let nativeKey = AppSortOrder.nativeIdentifier(for: privateReader)
        #expect(nativeKey == "test.reader:Reader.app")
        #expect(HostAppSort(mode: .custom, order: [nativeKey]).sort(apps) == [sharedReader, notes, privateReader])
        #expect(HostAppSort(mode: .custom, order: [nativeKey, nativeKey]).sort(apps) == [sharedReader, privateReader, notes])
    }

    @Test
    func segregatesProtectedCatalogFromOrdinaryCatalog() throws {
        let data = Data("""
        {"version":1,"apps":[
          {"scope":"private","directory":"Hidden.app","name":"Hidden","bundleIdentifier":"test.hidden","version":"1","isHidden":true,"isLocked":true}
        ]}
        """.utf8)
        #expect(throws: HostError.visibilityUnavailable) { try VisibleAppCatalog.decode(data) }
        let app = try #require(VisibleAppCatalog.decode(data, mode: .protected).first)
        #expect(app.isHidden && app.isLocked)
    }

    @Test
    func appListUsesPresentationOrderAndKeepsOrdinaryCatalogVisibleOnly() async {
        let visible = #"{"scope":"shared","directory":"Reader.app","name":"Reader","bundleIdentifier":"test.reader","version":"1"}"#
        let locked = #"{"scope":"private","directory":"Notes.app","name":"Notes","bundleIdentifier":"test.notes","version":"1","isLocked":true}"#
        let repository = AppRepository(host: LiveContainerHostClient(
            readCatalog: { Data(#"{"version":1,"apps":[\#(visible)]}"#.utf8) },
            readAppList: { Data(#"{"version":1,"apps":[\#(locked),\#(visible)]}"#.utf8) }
        ))
        let presentation = await repository.refreshAppList()
        #expect(presentation.usesAppListPresentation)
        #expect(presentation.apps.map(\.name) == ["Notes", "Reader"])
        #expect(presentation.apps.first?.isLocked == true)
        #expect(await repository.refresh().apps.map(\.name) == ["Reader"])
    }

    @Test(arguments: [#""isHidden":true"#, #""isLocked":true,"containers":[]"#, #""isLocked":true,"defaultContainerID":"daily""#])
    func rejectsUnsafeAppListPresentation(protection: String) async {
        let data = Data(#"{"version":1,"apps":[{"scope":"private","directory":"Notes.app","name":"Notes","bundleIdentifier":"test.notes","version":"1",\#(protection)}]}"#.utf8)
        #expect(throws: HostError.visibilityUnavailable) { try VisibleAppCatalog.decode(data, mode: .presentation) }
        let client = LiveContainerHostClient(readCatalog: { Data(#"{"version":1,"apps":[]}"#.utf8) }, readAppList: { data })
        let snapshot = await client.appListSnapshot()
        #expect(!snapshot.usesAppListPresentation && snapshot.host.connection == .connected && snapshot.apps.isEmpty)
    }

    @Test
    func failsClosedOnInvalidProviderData() async {
        let samples = [
            #"{"version":2,"apps":[]}"#,
            #"{"version":1,"apps":[{"scope":"private","directory":"../Guest.app","name":"Guest","bundleIdentifier":"guest","version":"1"}]}"#,
            #"{"version":1,"apps":[{"scope":"invalid","directory":"Guest.app","name":"Guest","bundleIdentifier":"guest","version":"1"}]}"#
        ]
        for sample in samples {
            let data = Data(sample.utf8)
            let result = await AppRepository(host: LiveContainerHostClient(readCatalog: { data })).refresh()
            #expect(!result.host.capabilities.contains(.listApps))
            #expect(result.apps.isEmpty)
            #expect(result.error != nil)
        }
    }
}
