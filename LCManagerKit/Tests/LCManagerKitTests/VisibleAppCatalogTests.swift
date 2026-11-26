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
