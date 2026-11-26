import Foundation
import Testing
@testable import LCManagerKit

struct LiveContainerProbeTests {
    @Test func environmentHintCannotValidateRootsByItself() {
        let info = LiveContainerProbe.diagnose(home: "/", group: "/", hasDefaults: false,
                                               hasSharedDefaults: false, hasGroupPath: false)
        #expect(info.hasRuntimeHints)
        #expect(info.privateRoot == .unavailable)
        #expect(info.sharedRoot == .unavailable)
    }

    @Test func missingAndInvalidRootsRemainUnavailableOrRejected() throws {
        try withFixture { fixture in
            #expect(diagnose(home: fixture.path, group: nil).privateRoot == .unavailable)
            #expect(diagnose(home: "relative", group: "/").privateRoot == .rejected)
            #expect(diagnose(home: "/a/../b", group: "/").sharedRoot == .rejected)
            let documents = fixture.appendingPathComponent("Documents")
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            try Data().write(to: documents.appendingPathComponent("Applications"))
            #expect(diagnose(home: fixture.path, group: nil).privateRoot == .rejected)
        }
    }

    @Test func diagnosesSeparateRootsAndAliasesWithoutReadingEntries() throws {
        try withFixture { fixture in
            let privatePath = fixture.appendingPathComponent("Documents/Applications")
            let sharedPath = fixture.appendingPathComponent("LiveContainer/Applications")
            let fileManager = FileManager.default
            try fileManager.createDirectory(at: privatePath, withIntermediateDirectories: true)
            try fileManager.createDirectory(at: sharedPath, withIntermediateDirectories: true)
            let invalidApp = privatePath.appendingPathComponent("Invalid.app")
            try fileManager.createDirectory(at: invalidApp, withIntermediateDirectories: false)
            let invalidPlist = Data("malformed plist".utf8)
            try invalidPlist.write(to: invalidApp.appendingPathComponent("LCAppInfo.plist"))
            let separate = diagnose(home: fixture.path, group: fixture.path)
            #expect(separate.privateRoot == .directory)
            #expect(separate.sharedRoot == .directory)

            try fileManager.removeItem(at: sharedPath)
            try fileManager.createSymbolicLink(at: sharedPath, withDestinationURL: privatePath)
            let aliased = diagnose(home: fixture.path, group: fixture.path)
            #expect(aliased.privateRoot == .directory)
            #expect(aliased.sharedRoot == .aliasesPrivate)
            #expect(try Data(contentsOf: invalidApp.appendingPathComponent("LCAppInfo.plist")) == invalidPlist)
        }
    }

    @Test func rejectsScopeEscapeThroughSymlink() throws {
        try withFixture { fixture in
            let home = fixture.appendingPathComponent("home")
            let outside = fixture.appendingPathComponent("outside")
            let documents = home.appendingPathComponent("Documents")
            try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
            try FileManager.default.createSymbolicLink(at: documents.appendingPathComponent("Applications"),
                                                       withDestinationURL: outside)
            #expect(diagnose(home: home.path, group: nil).privateRoot == .rejected)
        }
    }

    private func diagnose(home: String?, group: String?) -> HostDiagnostics {
        LiveContainerProbe.diagnose(home: home, group: group, hasDefaults: true,
                                   hasSharedDefaults: true, hasGroupPath: true)
    }

    private func withFixture(_ test: (URL) throws -> Void) throws {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: directory) }
        try test(directory)
    }
}
