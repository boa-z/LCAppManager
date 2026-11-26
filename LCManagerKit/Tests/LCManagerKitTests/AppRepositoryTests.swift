import Testing
@testable import LCManagerKit

struct AppRepositoryTests {
    @Test func identityDistinguishesScopeAndDirectory() async throws {
        let apps = try await MockHostClient().listApps()
        #expect(apps.count == 3)
        #expect(apps[0].bundleIdentifier == apps[1].bundleIdentifier)
        #expect(apps[0].id != apps[1].id)
        let otherCopy = try #require(LCAppID(scope: .private, relativeBundleDirectory: "Atlas-2.app"))
        #expect(apps[0].id != otherCopy)
    }

    @Test(arguments: ["", ".app", "Notes", "../Notes.app", "Nested/Notes.app", "Nested\\Notes.app", "bad\0.app"])
    func identityRejectsInvalidBundleDirectory(directory: String) {
        #expect(LCAppID(scope: .private, relativeBundleDirectory: directory) == nil)
    }

    @Test func demoIsExplicitAndSearchesNamesAndIdentifiers() async {
        let repository = AppRepository(host: MockHostClient())
        let snapshot = await repository.refresh()
        #expect(snapshot.host.connection == .demo)
        #expect(snapshot.host.capabilities == [.listApps])
        #expect(snapshot.error == nil)
        #expect(AppRepository.filter(snapshot.apps, query: " \n FIELD NOTES ").map(\.bundleIdentifier) == ["example.fieldnotes"])
        #expect(AppRepository.filter(snapshot.apps, query: "example.atlas").count == 2)
        #expect(AppRepository.filter(snapshot.apps, query: "\n ") == snapshot.apps)
        #expect(AppRepository.filter(snapshot.apps, query: "unmatched").isEmpty)
        #expect(await repository.refresh().apps == snapshot.apps)
    }

    @Test func unavailableCapabilityNeverRequestsApps() async {
        let snapshot = await AppRepository(host: UnsupportedHost()).refresh()
        #expect(snapshot.apps.isEmpty)
        #expect(snapshot.host.capabilities.isEmpty)
        #expect(snapshot.error == .visibilityUnavailable)
    }

    @Test func listingFailurePropagatesWithoutSubstitutingMockApps() async {
        let snapshot = await AppRepository(host: FailingHost()).refresh()
        #expect(snapshot.apps.isEmpty)
        #expect(snapshot.error == .visibilityUnavailable)
    }

    @Test func standaloneHostReturnsTypedError() async {
        let client = LiveContainerHostClient()
        let snapshot = await AppRepository(host: client).refresh()
        #expect(snapshot.host.connection == .disconnected)
        #expect(snapshot.apps.isEmpty)
        #expect(snapshot.error == .disconnected)
        do {
            _ = try await client.listApps()
            Issue.record("Expected a disconnected error")
        } catch {
            #expect(error == .disconnected)
        }
    }
}

private struct UnsupportedHost: LCHostClient {
    func hostInfo() async -> HostInfo {
        HostInfo(connection: .unsupported, capabilities: [])
    }

    func listApps() async throws(HostError) -> [LCManagedApp] {
        Issue.record("List endpoint was called without capability")
        throw .visibilityUnavailable
    }
}

private struct FailingHost: LCHostClient {
    func hostInfo() async -> HostInfo {
        HostInfo(connection: .demo, capabilities: [.listApps])
    }

    func listApps() async throws(HostError) -> [LCManagedApp] {
        throw .visibilityUnavailable
    }
}
