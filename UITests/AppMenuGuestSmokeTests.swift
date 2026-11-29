import XCTest

final class AppMenuGuestSmokeTests: XCTestCase {
    @MainActor
    func testContainerSelectionAndUninstallUseHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_MENU_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_MENU_HOST"]))
        let manager = try XCTUnwrap(environment["LCM_APP_MENU_MANAGER"])
        let documents = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_APP_MENU_DOCUMENTS"]))
        host.terminate()
        let keep = try makeFixture("Keep Fixture", in: documents)
        defer { removeFixture(keep) }
        let remove = try makeFixture("Delete Fixture", in: documents)
        defer { removeFixture(remove) }
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let keepCard = host.staticTexts["Keep Fixture"].firstMatch
        openMenu(for: keepCard, in: host)
        XCTAssertTrue(host.staticTexts[keep.bundle.lastPathComponent].exists, host.debugDescription)
        XCTAssertTrue(host.buttons["Primary Keep Fixture"].isSelected, host.debugDescription)
        let alternate = host.buttons["Alternate Keep Fixture"]
        XCTAssertTrue(alternate.isHittable, host.debugDescription)
        alternate.tap()
        let selected = host.staticTexts["Alternate Keep Fixture"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 6), host.debugDescription)

        openMenu(for: keepCard, in: host)
        XCTAssertTrue(alternate.isSelected, host.debugDescription)
        confirmUninstall(in: host).buttons["Cancel"].tap()
        XCTAssertTrue(keepCard.waitForExistence(timeout: 5))
        XCTAssertTrue(FileManager.default.fileExists(atPath: keep.bundle.path))

        openMenu(for: keepCard, in: host)
        confirmUninstall(in: host).buttons["Uninstall"].tap()
        let deleteData = host.alerts["Delete Data Folder"]
        XCTAssertTrue(deleteData.waitForExistence(timeout: 6), host.debugDescription)
        deleteData.buttons["No"].tap()
        XCTAssertTrue(keepCard.waitForNonExistence(timeout: 8), host.debugDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: keep.bundle.path))
        for folder in keep.containers {
            XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("marker.txt").path))
        }

        let removeCard = host.staticTexts["Delete Fixture"].firstMatch
        openMenu(for: removeCard, in: host)
        confirmUninstall(in: host).buttons["Uninstall"].tap()
        XCTAssertTrue(deleteData.waitForExistence(timeout: 6), host.debugDescription)
        deleteData.buttons["Delete"].tap()
        XCTAssertTrue(removeCard.waitForNonExistence(timeout: 8), host.debugDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: remove.bundle.path))
        for folder in remove.containers {
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        }
    }

    @MainActor
    private func openMenu(for card: XCUIElement, in host: XCUIApplication) {
        XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 10), host.debugDescription)
        for _ in 0..<5 where !card.isHittable { host.swipeUp() }
        for _ in 0..<5 where !card.isHittable { host.swipeDown() }
        XCTAssertTrue(card.isHittable, host.debugDescription)
        card.press(forDuration: 1)
        XCTAssertTrue(host.buttons["Settings"].firstMatch.waitForExistence(timeout: 5), host.debugDescription)
    }

    @MainActor
    private func confirmUninstall(in host: XCUIApplication) -> XCUIElement {
        host.buttons["Uninstall"].tap()
        let alert = host.alerts["Confirm Uninstallation"]
        XCTAssertTrue(alert.waitForExistence(timeout: 6), host.debugDescription)
        return alert
    }

    private func makeFixture(_ name: String, in documents: URL) throws -> (bundle: URL, containers: [URL]) {
        let identity = UUID().uuidString
        let bundle = documents.appendingPathComponent("Applications/Menu-\(identity).app")
        let data = documents.appendingPathComponent("Data/Application")
        let bundleID = "com.example.lcm.menu.\(identity)"
        let containerNames = ["Primary \(name)", "Alternate \(name)"]
        let containers = containerNames.map { _ in data.appendingPathComponent(UUID().uuidString) }
        let files = FileManager.default
        do {
            try files.createDirectory(at: bundle, withIntermediateDirectories: true)
            try writePlist([
                "CFBundleName": name, "CFBundleDisplayName": name, "CFBundleIdentifier": bundleID,
                "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1"
            ], in: bundle, named: "Info")
            let records = try zip(containers, containerNames).enumerated().map { index, record in
                let (folder, name) = record
                let metadata: [String: Any] = [
                    "folderName": folder.lastPathComponent, "name": name,
                    "appIdentifier": bundleID, "keychainGroupId": index
                ]
                try files.createDirectory(at: folder, withIntermediateDirectories: true)
                try writePlist(metadata, in: folder, named: "LCContainerInfo")
                try Data("Fixture".utf8).write(to: folder.appendingPathComponent("marker.txt"))
                return metadata
            }
            try writePlist([
                "LCPatchRevision": 7, "LCContainers": records, "LCDataUUID": containers[0].lastPathComponent
            ], in: bundle, named: "LCAppInfo")
        } catch {
            removeFixture((bundle: bundle, containers: containers))
            throw error
        }
        return (bundle: bundle, containers: containers)
    }

    private func writePlist(_ values: [String: Any], in directory: URL, named name: String) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
        try data.write(to: directory.appendingPathComponent("\(name).plist"), options: .atomic)
    }

    private func removeFixture(_ fixture: (bundle: URL, containers: [URL])) {
        for url in [fixture.bundle] + fixture.containers {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
