import XCTest

final class TweaksGuestSmokeTests: XCTestCase {
    @MainActor
    func testFilesImportsMultipleCopiesIntoOpenFolder() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_TWEAK_IMPORT_SOURCE"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_TWEAK_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_TWEAK_GUEST"])
        let source = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_TWEAK_IMPORT_SOURCE"]))
        let destination = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_TWEAK_IMPORT_DESTINATION"]))
        let filenames = ["Tweak Import One.dylib", "Tweak Import Two.dylib"]
        let importedFiles = filenames.map { destination.appendingPathComponent($0) }
        for file in importedFiles {
            XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        }
        defer {
            for file in importedFiles {
                try? FileManager.default.removeItem(at: file)
            }
        }

        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()
        XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 10), host.debugDescription)
        host.tabBars.buttons["Tweaks"].tap()
        host.staticTexts[destination.lastPathComponent].tap()
        let folder = host.navigationBars[destination.lastPathComponent]
        XCTAssertTrue(folder.waitForExistence(timeout: 5), host.debugDescription)
        folder.buttons["Add"].tap()
        host.buttons["Import Tweak"].tap()

        func fileCell(_ name: String) -> XCUIElement {
            host.cells.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        }

        let first = fileCell("Tweak Import One")
        if !first.waitForExistence(timeout: 3) {
            let browse = host.buttons["Browse"].firstMatch
            if browse.exists { browse.tap() }
            let localStorage = host.cells["DOC.sidebar.item.On My iPhone"]
            if localStorage.waitForExistence(timeout: 3) { localStorage.tap() }
            let provider = host.cells["LiveContainer, Container"]
            if provider.waitForExistence(timeout: 3) {
                provider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            }
            let sourceFolder = fileCell(source.lastPathComponent)
            if sourceFolder.waitForExistence(timeout: 3) {
                sourceFolder.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            }
            if !first.waitForExistence(timeout: 3) {
                let search = host.searchFields.firstMatch
                XCTAssertTrue(search.waitForExistence(timeout: 5), host.debugDescription)
                search.tap()
                search.typeText("Tweak Import\n")
            }
        }
        for filename in filenames {
            let file = fileCell((filename as NSString).deletingPathExtension)
            XCTAssertTrue(file.waitForExistence(timeout: 5), host.debugDescription)
            file.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        }
        let open = host.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitForExistence(timeout: 5), host.debugDescription)
        open.tap()

        for filename in filenames {
            XCTAssertTrue(host.switches["tweak-toggle-\(filename)"].waitForExistence(timeout: 10), host.debugDescription)
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent(filename).path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent(filename).path))
        }
    }

    @MainActor
    func testFolderPromptsAndNavigationUseHostTweaks() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_TWEAK_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_TWEAK_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_TWEAK_GUEST"])
        let tweakRoot = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_TWEAK_ROOT"]))
        let name = "000 Tweak \(UUID().uuidString.prefix(6))"
        let renamed = "\(name) Renamed"
        let originalFolder = tweakRoot.appendingPathComponent(name)
        let disabledFolder = tweakRoot.appendingPathComponent("\(name).disabled")
        let movedFolder = tweakRoot.appendingPathComponent("\(renamed).disabled")
        defer {
            for folder in [originalFolder, disabledFolder, movedFolder] {
                try? FileManager.default.removeItem(at: folder)
            }
        }

        func openTweaks(_ selected: String) {
            host.launchArguments = ["-selected", selected, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            host.launch()
            XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 10), host.debugDescription)
            let signingAlert = host.alerts["Error"]
            if signingAlert.staticTexts.containing(NSPredicate(
                format: "label BEGINSWITH %@", "LiveContainer is not signed with a development certificate"
            )).firstMatch.exists {
                signingAlert.buttons["OK"].tap()
            }
            host.tabBars.buttons["Tweaks"].tap()
            XCTAssertTrue(host.navigationBars["Tweaks"].waitForExistence(timeout: 5), host.debugDescription)
        }

        openTweaks(guest)
        host.navigationBars["Tweaks"].buttons["Add"].tap()
        host.buttons["New folder"].tap()
        let create = host.alerts["Enter the name of new folder"]
        XCTAssertTrue(create.waitForExistence(timeout: 5), host.debugDescription)
        let newName = create.textFields["tweak-name"]
        XCTAssertFalse(create.buttons["OK"].isEnabled)
        newName.tap()
        newName.typeText(name)
        create.buttons["OK"].tap()

        let row = host.staticTexts[name]
        XCTAssertTrue(row.waitForExistence(timeout: 5), host.debugDescription)
        XCTAssertTrue(FileManager.default.fileExists(atPath: originalFolder.path))
        let toggle = host.switches["tweak-toggle-\(name)"]
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5)).tap()
        let disabledToggle = host.switches["tweak-toggle-\(name).disabled"]
        XCTAssertTrue(disabledToggle.waitForExistence(timeout: 5), host.debugDescription)
        XCTAssertTrue(host.navigationBars["Tweaks"].exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: disabledFolder.path))

        row.tap()
        XCTAssertTrue(host.navigationBars[name].waitForExistence(timeout: 5), host.debugDescription)
        host.navigationBars[name].buttons["Tweaks"].tap()

        row.press(forDuration: 1)
        host.buttons["Rename"].firstMatch.tap()
        let rename = host.alerts["Enter New Name"]
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        let renameField = rename.textFields["tweak-name"]
        XCTAssertEqual(renameField.value as? String, name)
        rename.buttons["Cancel"].tap()
        XCTAssertTrue(disabledToggle.exists)
        XCTAssertTrue(FileManager.default.fileExists(atPath: disabledFolder.path))
        row.press(forDuration: 1)
        host.buttons["Rename"].firstMatch.tap()
        XCTAssertTrue(rename.waitForExistence(timeout: 5))
        renameField.tap()
        renameField.typeText(" Renamed")
        rename.buttons["OK"].tap()
        XCTAssertTrue(host.switches["tweak-toggle-\(renamed).disabled"].waitForExistence(timeout: 5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: disabledFolder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: movedFolder.path))

        host.terminate()
        openTweaks("ui")
        XCTAssertTrue(host.staticTexts[renamed].waitForExistence(timeout: 5), host.debugDescription)
    }
}
