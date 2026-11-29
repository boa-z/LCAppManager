import XCTest

final class AppSettingsGuestSmokeTests: XCTestCase {
    @MainActor
    func testAdoptUnusedDataFolderKeepsExistingFiles() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_LEGACY_CONTAINER_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_LEGACY_CONTAINER_HOST"]))
        let manager = try XCTUnwrap(environment["LCM_LEGACY_CONTAINER_MANAGER"])
        let fixture = try XCTUnwrap(environment["LCM_LEGACY_CONTAINER_APP"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_LEGACY_CONTAINER_PATH"]))
        let expectedOwner = try XCTUnwrap(environment["LCM_LEGACY_CONTAINER_OWNER"])
        let marker = folder.appendingPathComponent("marker.txt")
        let original = try Data(contentsOf: marker)
        let metadata = folder.appendingPathComponent("LCContainerInfo.plist")
        let originalMetadata = try? Data(contentsOf: metadata)
        let previousOwner = environment["LCM_LEGACY_CONTAINER_PREVIOUS_OWNER"]
        if previousOwner == nil { XCTAssertNil(originalMetadata) }
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let picker = host.buttons["Select Unused Containers"]
        reveal(picker, in: host)
        picker.tap()
        let name = folder.lastPathComponent
        let subtitle = host.staticTexts["\(name) - \(previousOwner ?? "Unknown app")"]
        XCTAssertTrue(subtitle.waitForExistence(timeout: 5), host.debugDescription)
        XCTAssertEqual(try? Data(contentsOf: metadata), originalMetadata)
        host.staticTexts[name].firstMatch.tap()
        host.buttons["Done"].tap()
        XCTAssertTrue(host.navigationBars[fixture].waitForExistence(timeout: 5))
        XCTAssertTrue(host.staticTexts[name].firstMatch.waitForExistence(timeout: 5))
        var adopted = try preferenceValues(in: folder, domain: "LCContainerInfo")
        XCTAssertEqual(adopted["appIdentifier"] as? String, expectedOwner)
        XCTAssertTrue((0..<128).contains(try XCTUnwrap(adopted["keychainGroupId"] as? Int)))
        if let originalMetadata {
            var previous = try XCTUnwrap(PropertyListSerialization.propertyList(from: originalMetadata, format: nil) as? [String: Any])
            XCTAssertEqual(previous.removeValue(forKey: "appIdentifier") as? String, previousOwner)
            adopted.removeValue(forKey: "appIdentifier")
            XCTAssertEqual(adopted as NSDictionary, previous as NSDictionary)
        }
        XCTAssertEqual(try Data(contentsOf: marker), original)
    }

    @MainActor
    func testNewlyLockedAppStorageConversionKeepsSettingsOpen() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_LOCKED_STORAGE_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_LOCKED_STORAGE_HOST"]))
        let manager = try XCTUnwrap(environment["LCM_LOCKED_STORAGE_MANAGER"])
        let fixture = try XCTUnwrap(environment["LCM_LOCKED_STORAGE_APP"])
        let directory = try XCTUnwrap(environment["LCM_LOCKED_STORAGE_DIRECTORY"])
        let folder = try XCTUnwrap(environment["LCM_LOCKED_STORAGE_CONTAINER"])
        let privateRoot = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_LOCKED_STORAGE_PRIVATE_ROOT"]))
        let sharedRoot = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_LOCKED_STORAGE_SHARED_ROOT"]))
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let settings = host.navigationBars[fixture]
        XCTAssertTrue(settings.waitForExistence(timeout: 5), host.debugDescription)
        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        bringSwitchAboveTabBar(lock, in: host)
        tapSwitch(lock)
        XCTAssertTrue(host.switches["app-hide"].waitForExistence(timeout: 8), host.debugDescription)
        host.swipeDown()

        for (title, next, source, destination) in [
            ("Convert to Shared App", "Convert to Private App", privateRoot, sharedRoot),
            ("Convert to Private App", "Convert to Shared App", sharedRoot, privateRoot)
        ] {
            let conversion = host.buttons[title]
            XCTAssertTrue(conversion.waitForExistence(timeout: 8), host.debugDescription)
            XCTAssertTrue(conversion.isEnabled)
            conversion.tap()
            let confirmation = host.alerts[title]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Move"].tap()
            XCTAssertTrue(host.buttons[next].waitForExistence(timeout: 8), host.debugDescription)
            XCTAssertTrue(settings.exists)

            let metadata = destination.appendingPathComponent("Applications/\(directory)/LCAppInfo.plist")
            let properties = try preferenceValues(in: metadata.deletingLastPathComponent(), domain: "LCAppInfo")
            XCTAssertEqual(properties["isLocked"] as? Bool, true)
            XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("Applications/\(directory)").path))
            let marker = destination.appendingPathComponent("Data/Application/\(folder)/Documents/marker.txt")
            XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "locked storage fixture\n")
            XCTAssertFalse(FileManager.default.fileExists(atPath: source.appendingPathComponent("Data/Application/\(folder)").path))
        }
    }

    @MainActor
    func testContainerDefaultsUseNativePreferenceDomains() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_CONTAINER_DEFAULTS_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CONTAINER_DEFAULTS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_CONTAINER_DEFAULTS_APP"])
        let container = try XCTUnwrap(environment["LCM_CONTAINER_DEFAULTS_NAME"])
        let preferences = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_CONTAINER_DEFAULTS_PATH"]))
        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.doubleTap()
        let entry = host.staticTexts[container].firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 5), host.debugDescription)
        entry.tap()
        let link = host.buttons["Container Preferences"]
        XCTAssertTrue(link.waitForExistence(timeout: 5), host.debugDescription)
        link.tap()

        let toggle = host.switches["Custom Toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5), host.debugDescription)
        XCTAssertEqual(toggle.value as? String, "0")
        tapSwitch(toggle)
        XCTAssertEqual(toggle.value as? String, "1")
        XCTAssertEqual(try preferenceValues(in: preferences, domain: "com.example.lcm.defaults")["customToggle"] as? String, "yes")

        let child = host.buttons["Advanced"]
        reveal(child, in: host)
        child.tap()
        XCTAssertTrue(host.navigationBars["Advanced"].waitForExistence(timeout: 5))
        let text = host.textFields["Message"]
        XCTAssertTrue(text.waitForExistence(timeout: 5), host.debugDescription)
        text.tap()
        text.typeText("hello\n")
        XCTAssertEqual(try preferenceValues(in: preferences, domain: "group.lcm.defaults")["message"] as? String, "hello")

        host.navigationBars.buttons.firstMatch.tap()
        XCTAssertEqual(toggle.value as? String, "1")
        host.navigationBars.buttons.firstMatch.tap()
        link.tap()
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "1")
    }

    private func preferenceValues(in directory: URL, domain: String) throws -> [String: Any] {
        let data = try Data(contentsOf: directory.appendingPathComponent(domain).appendingPathExtension("plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @MainActor
    func testJITScriptImportAndRemovalUseNativeMetadata() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_JIT_SCRIPT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_JIT_SCRIPT_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_JIT_SCRIPT_APP"])
        let file = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_JIT_SCRIPT_PATH"]))
        let metadata = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_JIT_SCRIPT_METADATA"]))
        let originalScript = try Data(contentsOf: file)
        func storedScript() throws -> String? {
            let document = try PropertyListSerialization.propertyList(from: Data(contentsOf: metadata),
                                                                      options: [], format: nil)
            return (document as? [String: Any])?["jitLaunchScriptJs"] as? String
        }

        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.doubleTap()
        let select = host.buttons["Select JIT Launch Script"]
        reveal(select, in: host)
        XCTAssertTrue(host.staticTexts["No file selected"].exists)
        select.tap()
        let cancel = host.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10), host.debugDescription)
        cancel.tap()
        XCTAssertTrue(select.waitForExistence(timeout: 5))
        XCTAssertNil(try storedScript())
        select.tap()
        let filename = file.deletingPathExtension().lastPathComponent
        let item = host.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filename)).firstMatch
        if !item.waitForExistence(timeout: 5) {
            let browse = host.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 15), !browse.isSelected { browse.tap() }
            let search = host.searchFields.firstMatch
            guard search.waitForExistence(timeout: 10) else {
                XCTFail(host.debugDescription)
                return
            }
            search.tap()
            search.typeText("\(filename)\n")
        }
        guard item.waitForExistence(timeout: 10) else {
            XCTFail(host.debugDescription)
            return
        }
        item.tap()
        let open = host.buttons["DOCPicker.actionButton"].firstMatch
        if open.waitForExistence(timeout: 3), open.isHittable { open.tap() }
        let loaded = host.staticTexts["Script Loaded"]
        XCTAssertTrue(loaded.waitForExistence(timeout: 8), host.debugDescription)
        XCTAssertEqual(try storedScript(), originalScript.base64EncodedString())
        XCTAssertEqual(try Data(contentsOf: file), originalScript)
        let toggle = host.switches["Launch with JIT"]
        tapSwitch(toggle)
        XCTAssertTrue(select.waitForNonExistence(timeout: 5))
        tapSwitch(toggle)
        XCTAssertTrue(loaded.waitForExistence(timeout: 5))
        host.buttons["Remove JIT Launch Script"].tap()
        XCTAssertTrue(host.staticTexts["No file selected"].waitForExistence(timeout: 5))
        XCTAssertNil(try storedScript())
    }

    @MainActor
    func testExternalDataFolderPickerUsesNativeHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_EXTERNAL_FOLDER_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_APP"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_PATH"]))
        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()

        let usesProtectedSettings = environment["LCM_EXTERNAL_FOLDER_PROTECTED"] == "1"
        if usesProtectedSettings {
            let lock = host.switches["app-lock"]
            reveal(lock, in: host)
            tapSwitch(lock)
            XCTAssertTrue(host.switches["app-hide"].waitForExistence(timeout: 5))
            host.swipeDown()
        }
        let picker = host.buttons["Select External Data Folder"]
        reveal(picker, in: host)
        picker.tap()
        if environment["LCM_EXTERNAL_FOLDER_SELECT"] != "1" {
            let cancel = host.buttons["Cancel"].firstMatch
            if cancel.waitForExistence(timeout: 4), cancel.isHittable {
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 5), host.debugDescription)
            } else {
                let open = host.buttons["DOCPicker.actionButton"]
                XCTAssertTrue(open.waitForExistence(timeout: 8), host.debugDescription)
                let window = host.windows.firstMatch
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.078)).press(
                    forDuration: 0.1,
                    thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                )
                XCTAssertTrue(open.waitForNonExistence(timeout: 5), host.debugDescription)
            }
            XCTAssertTrue(picker.waitForExistence(timeout: 5))
            XCTAssertFalse(host.alerts["Error"].exists)
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("LCContainerInfo.plist").path))
            return
        }

        let folderName = folder.lastPathComponent
        let title = host.buttons["\(folderName), Actions Menu"]
        let browse = host.buttons["Browse"].firstMatch
        if !title.exists, browse.waitForExistence(timeout: 20), !browse.isSelected { browse.tap() }
        if !title.waitForExistence(timeout: 5) {
            let search = host.searchFields.firstMatch
            guard search.waitForExistence(timeout: 8) else {
                XCTFail(host.debugDescription)
                return
            }
            search.tap()
            search.typeText("\(folderName)\n")
            let cell = host.cells.matching(NSPredicate(format: "label BEGINSWITH %@", folderName)).firstMatch
            guard cell.waitForExistence(timeout: 8) else {
                XCTFail(host.debugDescription)
                return
            }
            cell.tap()
        }
        let open = host.buttons["DOCPicker.actionButton"]
        guard open.waitForExistence(timeout: 5), title.waitForExistence(timeout: 5) else {
            XCTFail(host.debugDescription)
            return
        }
        open.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        if !open.waitForNonExistence(timeout: 3), open.isHittable {
            open.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        let warning = host.alerts["Adding Non-Local Container"]
        if warning.waitForExistence(timeout: 2) { warning.buttons["Continue"].tap() }

        let binding = host.staticTexts[folderName].firstMatch
        XCTAssertTrue(binding.waitForExistence(timeout: 8), host.debugDescription)
        let metadata = folder.appendingPathComponent("LCContainerInfo.plist")
        XCTAssertTrue(FileManager.default.fileExists(atPath: metadata.path))
        if usesProtectedSettings {
            let saved = try Data(contentsOf: metadata)
            binding.tap()
            host.buttons["Unbind From App"].tap()
            XCTAssertTrue(binding.waitForNonExistence(timeout: 8))
            XCTAssertEqual(try Data(contentsOf: metadata), saved)
        }
    }

    @MainActor
    func testOpenProtectedDataFolderUsesFiles() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_PROTECTED_FILES_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PROTECTED_FILES_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_PROTECTED_FILES_APP"])
        let container = try XCTUnwrap(environment["LCM_PROTECTED_FILES_CONTAINER"])
        let marker = try XCTUnwrap(environment["LCM_PROTECTED_FILES_MARKER"])
        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.doubleTap()
        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        tapSwitch(lock)
        XCTAssertTrue(host.switches["app-hide"].waitForExistence(timeout: 5))
        host.swipeDown()
        host.staticTexts[container].firstMatch.tap()
        host.buttons["Open Data Folder"].tap()
        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        XCTAssertTrue(files.cells.matching(NSPredicate(format: "label BEGINSWITH %@", marker))
            .firstMatch.waitForExistence(timeout: 10), files.debugDescription)
    }

    @MainActor
    func testExternalContainerSettingsAndDataReset() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_EXTERNAL_DETAILS"] == "1")
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_APP"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_PATH"]))
        let marker = folder.appendingPathComponent("external-reset-fixture.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.doubleTap()
        let binding = host.staticTexts[folder.lastPathComponent].firstMatch
        XCTAssertTrue(binding.waitForExistence(timeout: 5), host.debugDescription)
        binding.tap()

        if environment["LCM_EXTERNAL_DETAILS_UNAVAILABLE"] == "1" {
            let unavailable = host.staticTexts["This container is not available at this moment"]
            XCTAssertTrue(unavailable.waitForExistence(timeout: 5), host.debugDescription)
            let remove = host.buttons["Remove Container"]
            remove.tap()
            let confirm = host.alerts["Remove Container"]
            confirm.buttons["Cancel"].tap()
            XCTAssertTrue(unavailable.exists)
            remove.tap()
            confirm.buttons["Delete"].tap()
            XCTAssertTrue(binding.waitForNonExistence(timeout: 5))
            XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
            return
        }

        let isolation = host.switches["container-isolate-app-group"]
        XCTAssertTrue(isolation.waitForExistence(timeout: 5), host.debugDescription)
        if environment["LCM_EXTERNAL_DETAILS_OPEN"] == "1" {
            let open = host.buttons["Open Data Folder"]
            reveal(open, in: host)
            open.tap()
            let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
            let markerCell = files.cells.matching(NSPredicate(format: "label BEGINSWITH %@", "external-reset-fixture")).firstMatch
            XCTAssertTrue(markerCell.waitForExistence(timeout: 10), files.debugDescription)
            return
        }
        let metadataURL = folder.appendingPathComponent("LCContainerInfo.plist")
        let original = try NSDictionary(contentsOf: metadataURL, error: ())
        tapSwitch(isolation)
        let changed = try NSDictionary(contentsOf: metadataURL, error: ())
        XCTAssertNotEqual(changed["isolateAppGroup"] as? Bool, original["isolateAppGroup"] as? Bool)
        XCTAssertEqual(changed["keychainGroupId"] as? Int, original["keychainGroupId"] as? Int)

        let deleteData = host.buttons["Delete Data"]
        reveal(deleteData, in: host)
        deleteData.tap()
        let confirm = host.alerts["Delete Data"]
        confirm.buttons["Cancel"].tap()
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        deleteData.tap()
        confirm.buttons["Delete"].tap()
        let removed = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            !FileManager.default.fileExists(atPath: marker.path)
        }, object: nil)
        wait(for: [removed], timeout: 5)
        XCTAssertEqual(try NSDictionary(contentsOf: metadataURL, error: ()), changed)
        XCTAssertTrue(host.buttons["Unbind From App"].exists)
        XCTAssertFalse(host.buttons["Remove Container"].exists)
    }

    @MainActor
    func testExternalBindingSurvivesRestartAndUnbindPreservesData() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_EXTERNAL_FOLDER_REOPEN"] == "1")
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_APP"])
        let folder = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_EXTERNAL_FOLDER_PATH"]))
        let metadata = folder.appendingPathComponent("LCContainerInfo.plist")
        let savedMetadata = try Data(contentsOf: metadata)
        host.activate()
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()

        let binding = host.staticTexts[folder.lastPathComponent].firstMatch
        XCTAssertTrue(binding.waitForExistence(timeout: 6), host.debugDescription)
        let local = "Local \(UUID().uuidString.prefix(8))"
        host.buttons["New Data Folder"].tap()
        let input = host.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5), host.debugDescription)
        let suggestedName = try XCTUnwrap(input.value as? String)
        XCTAssertNotNil(UUID(uuidString: suggestedName))
        input.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: suggestedName.count) + local)
        XCTAssertEqual(input.value as? String, local)
        host.alerts.buttons["OK"].tap()
        XCTAssertTrue(host.staticTexts[local].firstMatch.waitForExistence(timeout: 8), host.debugDescription)

        binding.tap()
        let unbind = host.buttons["Unbind From App"]
        XCTAssertTrue(unbind.waitForExistence(timeout: 5), host.debugDescription)
        unbind.tap()
        XCTAssertTrue(binding.waitForNonExistence(timeout: 8), host.debugDescription)
        XCTAssertEqual(try Data(contentsOf: metadata), savedMetadata)
        host.navigationBars.buttons["My Apps"].tap()
    }

    @MainActor
    func testForceSignUsesNativeHostWithoutCertificate() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_FORCE_SIGN_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_FORCE_SIGN_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_FORCE_SIGN_APP"])
        if let guest = environment["LCM_APP_SETTINGS_GUEST"] {
            host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            host.launch()
        } else {
            host.activate()
        }
        let card = host.staticTexts[fixture].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let sign = host.buttons["Force Sign"]
        reveal(sign, in: host)
        let statistics = host.staticTexts["Statistics"]
        reveal(statistics, in: host)
        XCTAssertLessThan(sign.frame.minY, statistics.frame.minY)
        sign.tap()
        let confirmation = host.alerts["Force Sign"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        sign.tap()
        confirmation.buttons["OK"].tap()
        let error = host.alerts["Error"]
        let skipped = error.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "LiveContainer skipped signing"))
            .firstMatch
        XCTAssertTrue(skipped.waitForExistence(timeout: 10), host.debugDescription)
        error.buttons["OK"].tap()
        XCTAssertTrue(host.navigationBars[fixture].exists)
    }

    @MainActor
    func testCompatibilitySettingsUseNativeHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_SETTINGS_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        host.activate()
        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.press(forDuration: 1)
        host.buttons["Settings"].firstMatch.tap()
        let settings = host.navigationBars[fixture]
        guard settings.waitForExistence(timeout: 6) else {
            XCTFail(host.debugDescription)
            return
        }

        for name in ["Use LiveContainer's Bundle ID", "Spoof SDK Version"] {
            let setting = host.switches[name]
            reveal(setting, in: host)
            bringSwitchAboveTabBar(setting, in: host)
            let initial = try XCTUnwrap(setting.value as? String)
            let expected = initial == "0" ? "1" : "0"
            tapSwitch(setting)
            expectSwitchValue(setting, expected)
            tapSwitch(setting)
            expectSwitchValue(setting, initial)
            XCTAssertTrue(settings.exists)
        }
        if environment["LCM_APP_SETTINGS_DISABLE_CLASSIC_MODE"] == "1" {
            let classicMode = host.switches["app-compatibility-mode"]
            for _ in 0..<4 where !classicMode.isHittable { host.swipeDown() }
            XCTAssertTrue(classicMode.isHittable, host.debugDescription)
            XCTAssertTrue(classicMode.isEnabled)
            XCTAssertEqual(classicMode.value as? String, "1")
            bringSwitchAboveTabBar(classicMode, in: host)
            tapSwitch(classicMode)
            expectSwitchValue(classicMode, "0")
            XCTAssertFalse(classicMode.isEnabled)
        }
    }

    @MainActor
    func testLockAndHideLiveInAppSettings() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_SETTINGS_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        if let guest = environment["LCM_APP_SETTINGS_GUEST"] {
            host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            host.launch()
        } else {
            host.activate()
        }
        XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 10), host.debugDescription)
        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        if !card.isHittable {
            let search = host.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5), host.debugDescription)
            search.tap()
            search.typeText(fixture)
        }
        XCTAssertTrue(card.waitForExistence(timeout: 5), host.debugDescription)
        card.press(forDuration: 1)
        XCTAssertFalse(host.buttons["Lock App"].exists)
        XCTAssertFalse(host.buttons["Hide App"].exists)
        host.buttons["Settings"].firstMatch.tap()

        let settings = host.navigationBars[fixture]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        let bundleFolder = host.staticTexts["Bundle Folder"]
        let remarkField = host.textFields["app-remark"]
        let tweakFolder = host.staticTexts["Tweak Folder"]
        XCTAssertTrue(bundleFolder.exists)
        XCTAssertTrue(remarkField.exists)
        XCTAssertTrue(tweakFolder.exists)
        XCTAssertLessThan(bundleFolder.frame.minY, remarkField.frame.minY)
        XCTAssertLessThan(remarkField.frame.minY, tweakFolder.frame.minY)
        XCTAssertFalse(host.buttons["Launch Settings"].exists)
        XCTAssertFalse(host.switches["app-hide"].exists)
        let helperProcesses = host.switches["Helper Process Support"]
        let jit = host.switches["Launch with JIT"]
        reveal(jit, in: host)
        XCTAssertTrue(helperProcesses.exists)
        XCTAssertLessThan(helperProcesses.frame.minY, jit.frame.minY)
        let initialJITState = try XCTUnwrap(jit.value as? String)
        bringSwitchAboveTabBar(jit, in: host)
        tapSwitch(jit)
        expectSwitchValue(jit, initialJITState == "1" ? "0" : "1")
        tapSwitch(jit)
        expectSwitchValue(jit, initialJITState)

        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        bringSwitchAboveTabBar(lock, in: host)
        XCTAssertTrue(lock.isEnabled)
        if jit.isHittable {
            XCTAssertLessThan(jit.frame.minY, lock.frame.minY)
        }
        XCTAssertEqual(lock.value as? String, "0")
        tapSwitch(lock)
        let hide = host.switches["app-hide"]
        reveal(hide, in: host)
        XCTAssertLessThan(lock.frame.minY, hide.frame.minY)
        XCTAssertEqual(lock.value as? String, "1")
        XCTAssertTrue(settings.exists)
        XCTAssertTrue(host.staticTexts["To completely hide apps, enable Strict Hiding mode in settings."].exists)
        if environment["LCM_APP_SETTINGS_CHECK_SECTIONS"] == "1" {
            checkSettingsOrder(in: host)
            for _ in 0..<8 where !lock.isHittable { host.swipeDown() }
        }
        if let languageCode = environment["LCM_APP_SETTINGS_LANGUAGE"] {
            let language = host.buttons["app-language-picker"]
            reveal(language, in: host)
            language.tap()
            let option = host.descendants(matching: .any)["app-language-\(languageCode)"].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), host.debugDescription)
            option.tap()
            host.navigationBars.buttons[fixture].tap()
            let name = Locale(identifier: "en_US").localizedString(forIdentifier: languageCode) ?? languageCode
            XCTAssertTrue(language.label.contains(name), language.debugDescription)
            language.tap()
            let automatic = host.buttons["Auto"]
            XCTAssertTrue(automatic.waitForExistence(timeout: 5), host.debugDescription)
            automatic.tap()
            host.navigationBars.buttons[fixture].tap()
            XCTAssertTrue(language.label.contains("Auto"), language.debugDescription)
        }
        let remark = host.textFields.matching(identifier: "app-remark").firstMatch
        for _ in 0..<5 where !remark.isHittable { host.swipeDown() }
        XCTAssertTrue(remark.isHittable, host.debugDescription)
        let originalRemark = (remark.value as? String).flatMap { $0 == remark.placeholderValue ? nil : $0 } ?? ""
        remark.tap()
        remark.typeText("x")
        XCTAssertEqual(remark.value as? String, originalRemark + "x")
        remark.typeText(XCUIKeyboardKey.delete.rawValue)
        let restoredRemark = (remark.value as? String).flatMap { $0 == remark.placeholderValue ? nil : $0 } ?? ""
        XCTAssertEqual(restoredRemark, originalRemark)
        remark.typeText("\n")
        let newFolder = host.buttons["New Data Folder"]
        XCTAssertTrue(newFolder.isHittable, host.debugDescription)
        newFolder.tap()
        let folderField = host.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(folderField.waitForExistence(timeout: 5))
        let folder = try XCTUnwrap(folderField.value as? String)
        XCTAssertNotNil(UUID(uuidString: folder))
        host.alerts.buttons["OK"].tap()
        let created = host.staticTexts[folder].firstMatch
        XCTAssertTrue(created.waitForExistence(timeout: 8), host.debugDescription)
        created.tap()
        let isolation = host.switches["container-isolate-app-group"]
        XCTAssertTrue(isolation.waitForExistence(timeout: 8), host.debugDescription)
        tapSwitch(isolation)
        XCTAssertEqual(isolation.value as? String, "1")
        let keychain = host.buttons["Clean Up Keychain"]
        keychain.tap()
        let confirmation = host.alerts["Clean Up Keychain"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(host.navigationBars[folder].exists)
        host.buttons["Unbind From App"].tap()
        XCTAssertTrue(created.waitForNonExistence(timeout: 8))
        let unused = host.buttons["Select Unused Containers"]
        reveal(unused, in: host)
        unused.tap()
        let subtitle = host.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "\(folder) - ")).firstMatch
        XCTAssertTrue(subtitle.waitForExistence(timeout: 8))
        XCTAssertFalse(host.buttons["Done"].exists)
        host.staticTexts[folder].firstMatch.tap()
        host.buttons["Done"].tap()
        XCTAssertTrue(created.waitForExistence(timeout: 8))
        created.tap()
        host.buttons["Remove Container"].tap()
        host.alerts["Remove Container"].buttons["Delete"].tap()
        XCTAssertTrue(created.waitForNonExistence(timeout: 8))
        XCTAssertTrue(settings.exists)
        reveal(hide, in: host)
        bringSwitchAboveTabBar(hide, in: host)
        tapSwitch(hide)
        guard host.navigationBars["My Apps"].waitForExistence(timeout: 8) else {
            XCTFail(host.debugDescription)
            return
        }
        XCTAssertTrue(card.waitForNonExistence(timeout: 8))

        let hidden = host.buttons["Unlock Hidden Apps"].firstMatch
        reveal(hidden, in: host)
        XCTAssertFalse(host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch.exists)
    }

    @MainActor
    func testCancellingAuthenticationKeepsHiddenAppConcealed() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_SETTINGS_CANCEL_AUTH"] == "1")
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        let guest = try XCTUnwrap(environment["LCM_APP_SETTINGS_GUEST"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        let placeholder = host.buttons["Unlock Hidden Apps"].firstMatch
        reveal(placeholder, in: host)
        XCTAssertFalse(card.exists)
        placeholder.tap()
        let authentication = XCUIApplication(bundleIdentifier: "com.apple.LocalAuthenticationUIService")
        let cancel = authentication.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 8), authentication.debugDescription)
        cancel.tap()
        let retry = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: placeholder)
        XCTAssertEqual(XCTWaiter.wait(for: [retry], timeout: 8), .completed)
        XCTAssertFalse(card.exists)
    }

    @MainActor
    func testUnhideAndUnlockRestoreTheAppToMyApps() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_RESTORE_HIDDEN_DIRECTORY"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        let guest = try XCTUnwrap(environment["LCM_APP_SETTINGS_GUEST"])
        let directory = try XCTUnwrap(environment["LCM_RESTORE_HIDDEN_DIRECTORY"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        let placeholder = host.buttons["Unlock Hidden Apps"].firstMatch
        reveal(placeholder, in: host)
        XCTAssertFalse(card.exists)
        placeholder.tap()
        reveal(card, in: host)
        card.press(forDuration: 1)
        host.buttons["Settings"].firstMatch.tap()
        let hide = host.switches["app-hide"]
        reveal(hide, in: host)
        XCTAssertEqual(hide.value as? String, "1")
        bringSwitchAboveTabBar(hide, in: host)
        tapSwitch(hide)
        XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 8))

        host.tabBars.buttons["Settings"].tap()
        host.tabBars.buttons["Apps"].tap()
        let lockedRun = host.buttons["run-locked-Private-\(directory)"]
        for _ in 0..<6 where !lockedRun.isHittable { host.swipeDown() }
        XCTAssertTrue(lockedRun.isHittable, host.debugDescription)
        card.press(forDuration: 1)
        host.buttons["Settings"].firstMatch.tap()
        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        XCTAssertEqual(lock.value as? String, "1")
        XCTAssertEqual(hide.value as? String, "0")
        bringSwitchAboveTabBar(lock, in: host)
        tapSwitch(lock)
        expectSwitchValue(lock, "0")
        XCTAssertFalse(hide.exists)
        XCTAssertTrue(host.navigationBars[fixture].exists)
        host.navigationBars.buttons["My Apps"].tap()
        XCTAssertTrue(host.buttons["run-Private-\(directory)"].waitForExistence(timeout: 8))
        XCTAssertFalse(lockedRun.exists)
    }

    @MainActor
    func testAppSettingsUseSimplifiedChineseLabels() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_SETTINGS_ZH_HANS"] == "1")
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        let guest = try XCTUnwrap(environment["LCM_APP_SETTINGS_GUEST"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        host.launch()

        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.press(forDuration: 1)
        host.buttons["设置"].firstMatch.tap()
        XCTAssertTrue(host.navigationBars[fixture].waitForExistence(timeout: 5))
        XCTAssertTrue(host.staticTexts["包文件名"].exists)
        let unused = host.buttons["选择未使用的容器"]
        reveal(unused, in: host)
        unused.tap()
        XCTAssertTrue(host.navigationBars["选择未使用的容器"].waitForExistence(timeout: 5))
        XCTAssertFalse(host.buttons["完成"].exists)
        host.buttons["取消"].tap()
        XCTAssertTrue(host.navigationBars[fixture].exists)
        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        XCTAssertEqual(lock.label, "锁定App")
        XCTAssertFalse(host.switches["app-hide"].exists)
    }

    @MainActor
    private func checkSettingsOrder(in host: XCUIApplication) {
        let bundleFolder = host.staticTexts["Bundle Folder"]
        for _ in 0..<5 where !bundleFolder.isHittable { host.swipeDown() }
        let rows = [
            host.switches["app-lock"],
            host.switches["app-hide"],
            host.descendants(matching: .any)["app-multitask"].firstMatch,
            host.buttons["app-language-picker"],
            host.switches["Fix File Picker"],
            host.switches["Fix Local Notifications"],
            host.switches["Fix Background Processing Tasks"],
            host.switches["Use LiveContainer's Bundle ID"],
            host.descendants(matching: .any)["app-orientation-lock"].firstMatch,
            host.switches["Hide LiveContainer from dyld API"],
            host.switches["Don’t Inject TweakLoader"],
            host.descendants(matching: .any)["app-compatibility-mode"].firstMatch,
            host.switches["Spoof SDK Version"],
            host.switches["(Legacy) Fix File Picker"],
            host.buttons["Force Sign"],
            host.staticTexts["Last Opened"],
            host.staticTexts["Installation Date"]
        ]
        let window = host.windows.firstMatch
        var previous = bundleFolder
        for row in rows {
            for _ in 0..<6 where !row.isHittable {
                window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(
                    forDuration: 0.12,
                    thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.44))
                )
            }
            guard row.isHittable else {
                XCTFail("Missing App Settings row \(row)\n\(host.debugDescription)")
                return
            }
            if previous.isHittable {
                XCTAssertLessThan(previous.frame.minY, row.frame.minY)
            }
            previous = row
        }
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in host: XCUIApplication) {
        for _ in 0..<5 where !element.isHittable { host.swipeUp() }
        XCTAssertTrue(element.isHittable, host.debugDescription)
    }

    @MainActor
    private func bringSwitchAboveTabBar(_ element: XCUIElement, in host: XCUIApplication) {
        let window = host.windows.firstMatch
        for _ in 0..<3 where element.frame.midY > window.frame.minY + window.frame.height * 0.8 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.73)).press(
                forDuration: 0.1,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            )
        }
    }

    @MainActor
    private func expectSwitchValue(_ element: XCUIElement, _ value: String) {
        let expected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expected], timeout: 5), .completed)
    }

    @MainActor
    private func tapSwitch(_ element: XCUIElement) {
        let control = element.switches.firstMatch
        if control.isHittable {
            control.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
        }
    }
}
