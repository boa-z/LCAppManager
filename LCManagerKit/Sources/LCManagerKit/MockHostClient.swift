public struct MockHostClient: LCHostClient {
    public init() {}

    public func hostInfo() async -> HostInfo {
        HostInfo(connection: .demo, capabilities: [.listApps])
    }

    public func listApps() async throws(HostError) -> [LCManagedApp] {
        let fixtures: [(LCAppID.Scope, String, String, String, String)] = [
            (.private, "Atlas.app", "Atlas Reader", "example.atlas", "2.4"),
            (.shared, "Atlas.app", "Atlas Reader", "example.atlas", "2.3"),
            (.private, "FieldNotes.app", "Field Notes", "example.fieldnotes", "1.8")
        ]
        return fixtures.compactMap { scope, directory, name, identifier, version in
            LCAppID(scope: scope, relativeBundleDirectory: directory).map {
                LCManagedApp(id: $0, name: name, bundleIdentifier: identifier, version: version)
            }
        }
    }
}
