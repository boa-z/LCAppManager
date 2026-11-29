import XCTest

final class HostBridgeSmokeTests: XCTestCase {
    @MainActor
    func testForceSignConfirmsUnsignedAndReportsFailure() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"]))
            .appendingPathComponent("SigningUI-\(UUID().uuidString)")
        let bundle = fixture.appendingPathComponent("Home/Documents/Applications/Signing Fixture.app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let info = ["CFBundleName": "Signing Fixture", "CFBundleIdentifier": "test.signing",
                    "CFBundleVersion": "1", "CFBundleExecutable": "Fixture"]
        for (name, values) in [("Info", info as [String: Any]), ("LCAppInfo", ["LCPatchRevision": 7, "dontSign": true])] {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: bundle.appendingPathComponent("\(name).plist"))
        }
        try Data("fixture".utf8).write(to: bundle.appendingPathComponent("Fixture"))
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture.path
        app.launchEnvironment["LCM_FORCE_SIGN_FIXTURE"] = fixture.path
        app.launch()
        let card = app.staticTexts["Signing Fixture"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        let sign = app.buttons["Force Sign"]
        for _ in 0..<4 where !sign.isHittable { app.swipeUp() }
        XCTAssertTrue(sign.isHittable, app.debugDescription)

        sign.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(sign.isEnabled)
        sign.tap()
        app.alerts.buttons["OK"].tap()
        let error = app.alerts["Error"]
        let result = error.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "LiveContainer skipped signing"))
            .firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 6), app.debugDescription)
        error.buttons["OK"].tap()
        XCTAssertTrue(app.navigationBars["Signing Fixture"].exists)
        XCTAssertTrue(sign.isEnabled)
    }

    @MainActor
    func testAppCompatibilitySettingsPersistAndRestore() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"]))
            .appendingPathComponent("CompatibilityUI-\(UUID().uuidString)")
        let bundle = fixture.appendingPathComponent("Home/Documents/Applications/Compatibility Fixture.app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let manifest = bundle.appendingPathComponent("Info.plist")
        let metadata = bundle.appendingPathComponent("LCAppInfo.plist")
        let info = ["CFBundleName": "Compatibility Fixture", "CFBundleIdentifier": "test.compatibility",
                    "CFBundleVersion": "2", "CFBundleExecutable": "Fixture"]
        for (url, values) in [(manifest, info as [String: Any]), (metadata, ["LCPatchRevision": 7])] {
            try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0).write(to: url)
        }
        try Data().write(to: bundle.appendingPathComponent("Fixture"))
        let plist: (URL) throws -> [String: Any] = { url in
            try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture.path
        app.launchEnvironment["LCM_COMPATIBILITY_FIXTURE"] = fixture.path
        app.launch()
        let card = app.staticTexts["Compatibility Fixture"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()

        let useHostID = "Use LiveContainer's Bundle ID"
        let sdk = "Spoof SDK Version"
        toggleSetting(useHostID, in: app)
        XCTAssertEqual(try plist(manifest)["CFBundleIdentifier"] as? String, "test.host")
        toggleSetting(sdk, in: app)
        XCTAssertEqual(try plist(metadata)["spoofSDKVersion"] as? Int, 0x1a0000)

        app.navigationBars.buttons["My Apps"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 5), app.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()
        toggleSetting(sdk, in: app)
        XCTAssertEqual(try plist(metadata)["spoofSDKVersion"] as? Int, 0)
        toggleSetting(useHostID, in: app)
        XCTAssertEqual(try plist(manifest)["CFBundleIdentifier"] as? String, "test.compatibility")
        XCTAssertNil(try plist(metadata)["LCOrignalBundleIdentifier"])
    }

    @MainActor
    func testStorageConversionStaysInAppSettings() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"]))
            .appendingPathComponent("Storage-\(UUID().uuidString)")
        let original = fixture.appendingPathComponent("Home/Documents/Applications/Storage Fixture.app")
        let group = fixture.appendingPathComponent("Group")
        let shared = group.appendingPathComponent("LiveContainer/Applications/Storage Fixture.app")
        let files = FileManager.default
        try files.createDirectory(at: original, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: fixture) }
        try files.createDirectory(at: group, withIntermediateDirectories: true)
        let info = ["CFBundleName": "Storage Fixture", "CFBundleIdentifier": "test.storage", "CFBundleVersion": "2"]
        for (name, values) in [("Info", info as [String: Any]), ("LCAppInfo", ["LCPatchRevision": 7])] {
            let data = try PropertyListSerialization.data(fromPropertyList: values, format: .binary, options: 0)
            try data.write(to: original.appendingPathComponent("\(name).plist"))
        }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture.path
        app.launch()
        let card = app.staticTexts["Storage Fixture"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleTap()

        let toShared = app.buttons["Convert to Shared App"]
        let toPrivate = app.buttons["Convert to Private App"]
        XCTAssertTrue(toShared.waitForExistence(timeout: 6), app.debugDescription)
        toShared.tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(files.fileExists(atPath: original.path))
        XCTAssertFalse(files.fileExists(atPath: shared.path))

        toShared.tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(toPrivate.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Storage Fixture"].exists)
        XCTAssertTrue(files.fileExists(atPath: shared.path))
        XCTAssertFalse(files.fileExists(atPath: original.path))

        toPrivate.tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(toShared.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Storage Fixture"].exists)
        XCTAssertTrue(files.fileExists(atPath: original.path))
        XCTAssertFalse(files.fileExists(atPath: shared.path))

        toShared.tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(toPrivate.waitForExistence(timeout: 6), app.debugDescription)
        toggleSetting("app-lock", in: app)
        XCTAssertTrue(app.switches["app-hide"].waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(app.navigationBars["Storage Fixture"].exists)
        app.swipeDown()
        XCTAssertTrue(toPrivate.isEnabled, app.debugDescription)
        toPrivate.tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(toShared.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(files.fileExists(atPath: original.path))
        XCTAssertFalse(files.fileExists(atPath: shared.path))
        toShared.tap()
        app.alerts.buttons["Move"].tap()
        XCTAssertTrue(toPrivate.waitForExistence(timeout: 6), app.debugDescription)
        XCTAssertTrue(files.fileExists(atPath: shared.path))
        XCTAssertFalse(files.fileExists(atPath: original.path))
        toggleSetting("app-hide", in: app)
        XCTAssertTrue(app.navigationBars["My Apps"].waitForExistence(timeout: 6), app.debugDescription)
    }

    @MainActor
    func testRunButtonDisplaysHostSigningProgress() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launchEnvironment["LCM_BRIDGE_SIGNING_PROGRESS"] = "1"
        app.launch()

        let run = app.buttons["run-Private-Launch & Read.app"]
        XCTAssertTrue(run.waitForExistence(timeout: 10), app.debugDescription)
        run.tap()
        let progress = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (run.value as? String)?.contains("42") == true
        }, object: run)
        XCTAssertEqual(XCTWaiter.wait(for: [progress], timeout: 3), .completed, app.debugDescription)

        let finished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            run.isEnabled && (run.value as? String)?.contains("42") != true
        }, object: run)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 8), .completed, app.debugDescription)
    }

    @MainActor
    func testLockedCardStaysVisibleAndRunsTheSelectedCopy() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        let record = URL(fileURLWithPath: fixture).appendingPathComponent("protected-launch.txt")
        if FileManager.default.fileExists(atPath: record.path) { try FileManager.default.removeItem(at: record) }
        app.launch()

        let card = app.descendants(matching: .any)["app-Private-Launch & Read.app"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        card.press(forDuration: 1)
        XCTAssertFalse(app.buttons["Lock App"].exists)
        XCTAssertFalse(app.buttons["Hide App"].exists)
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertFalse(app.switches["app-hide"].exists)
        toggleSetting("app-lock", in: app)
        XCTAssertTrue(app.switches["app-hide"].waitForExistence(timeout: 6))
        app.navigationBars.buttons["My Apps"].tap()
        let play = app.buttons["run-locked-Private-Launch & Read.app"]
        XCTAssertTrue(play.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: record.path))
        play.tap()
        let recorded = NSPredicate { _, _ in FileManager.default.fileExists(atPath: record.path) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: recorded, object: nil)],
                                      timeout: 5), .completed)
        let route = URLComponents(string: try String(contentsOf: record, encoding: .utf8))
        XCTAssertEqual(route?.queryItems?.first(where: { $0.name == "bundle-name" })?.value, "Launch & Read.app")
        XCTAssertFalse(app.staticTexts["Hidden Policy"].exists)
        XCTAssertTrue(play.waitForNonExistence(timeout: 6))
        let target = app.descendants(matching: .any)["protected-app-Private-Launch & Read.app"].firstMatch
        target.doubleTap()
        toggleSetting("app-lock", in: app)
        app.navigationBars.buttons["My Apps"].tap()
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        try FileManager.default.removeItem(at: record)
    }

    @MainActor
    func testLockedCardAlternateRunUsesAuthenticatedLaunch() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        let root = URL(fileURLWithPath: fixture)
        let metadata = root.appendingPathComponent("Home/Documents/Applications/Launch & Read.app/LCAppInfo.plist")
        let original = try Data(contentsOf: metadata)
        defer { try? original.write(to: metadata, options: .atomic) }
        var settings = try XCTUnwrap(PropertyListSerialization.propertyList(from: original, format: nil) as? [String: Any])
        settings["isLocked"] = true
        settings["MultitaskSpecified"] = 2
        try PropertyListSerialization.data(fromPropertyList: settings, format: .binary, options: 0)
            .write(to: metadata, options: .atomic)

        let route = root.appendingPathComponent("protected-launch.txt")
        let mode = root.appendingPathComponent("protected-launch-mode.txt")
        for file in [route, mode] where FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.removeItem(at: file)
        }
        defer {
            try? FileManager.default.removeItem(at: route)
            try? FileManager.default.removeItem(at: mode)
        }
        app.launch()
        let card = app.staticTexts["Launch & Read"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        for _ in 0..<4 where !card.isHittable { app.swipeUp() }
        XCTAssertTrue(card.isHittable, app.debugDescription)
        card.press(forDuration: 1)
        let run = app.buttons["Run"].firstMatch
        XCTAssertTrue(run.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(app.buttons["Daily"].exists)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mode.path))
        run.tap()
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: route.path)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [finished], timeout: 6), .completed)
        XCTAssertEqual(try String(contentsOf: mode, encoding: .utf8), "0")
        let launch = URLComponents(string: try String(contentsOf: route, encoding: .utf8))
        XCTAssertEqual(launch?.queryItems?.first(where: { $0.name == "bundle-name" })?.value, "Launch & Read.app")
    }

    @MainActor
    func testProtectionManagementRestoresPublicCatalog() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()

        let card = app.descendants(matching: .any)["app-Private-Launch & Read.app"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
        card.doubleTap()
        toggleSetting("app-lock", in: app)
        toggleSetting("app-hide", in: app)
        XCTAssertTrue(card.waitForNonExistence(timeout: 8), app.debugDescription)

        let protection = app.buttons["Unlock Hidden Apps"].firstMatch
        for _ in 0..<4 where !protection.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(app.staticTexts["Hidden Apps"].exists, app.debugDescription)
        XCTAssertTrue(protection.isHittable, app.debugDescription)
        protection.tap()
        let target = app.staticTexts.matching(identifier: "protected-app-Private-Launch & Read.app")
            .matching(NSPredicate(format: "label == %@", "Launch & Read")).firstMatch
        for _ in 0..<3 where !target.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(target.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertTrue(app.navigationBars["My Apps"].exists)
        XCTAssertTrue(app.staticTexts["Hidden Apps"].exists)
        let run = app.buttons["run-protected-Private-Launch & Read.app"]
        XCTAssertTrue(run.waitForExistence(timeout: 5), app.debugDescription)
        run.tap()
        let record = URL(fileURLWithPath: fixture).appendingPathComponent("protected-launch.txt")
        let recorded = NSPredicate { _, _ in FileManager.default.fileExists(atPath: record.path) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: recorded, object: nil)],
                                      timeout: 5), .completed)
        let route = URLComponents(string: try String(contentsOf: record, encoding: .utf8))
        XCTAssertEqual(route?.host, "livecontainer-launch")
        XCTAssertEqual(route?.queryItems?.first(where: { $0.name == "bundle-name" })?.value, "Launch & Read.app")
        XCTAssertEqual(route?.queryItems?.first(where: { $0.name == "container-folder-name" })?.value, "daily")
        XCTAssertFalse(card.exists)

        for _ in 0..<5 where !target.isHittable { app.swipeUp() }
        XCTAssertTrue(target.isHittable, app.debugDescription)
        target.press(forDuration: 1)
        XCTAssertFalse(app.buttons["Lock App"].exists)
        XCTAssertFalse(app.buttons["Hide App"].exists)
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 5), app.debugDescription)
        settings.tap()
        let tweakFolder = app.descendants(matching: .any)["app-tweak-folder"].firstMatch
        XCTAssertTrue(tweakFolder.waitForExistence(timeout: 5), app.debugDescription)
        tweakFolder.tap()
        app.buttons["Guest Tweaks"].firstMatch.tap()
        let helperProcesses = app.switches["Helper Process Support"]
        XCTAssertTrue(helperProcesses.waitForExistence(timeout: 5), app.debugDescription)
        helperProcesses.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let language = app.descendants(matching: .any)["app-language-picker"].firstMatch
        for _ in 0..<3 where !language.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(language.isHittable, app.debugDescription)
        language.tap()
        let traditionalChinese = app.descendants(matching: .any)["app-language-zh-Hant"].firstMatch
        XCTAssertTrue(traditionalChinese.waitForExistence(timeout: 5), app.debugDescription)
        traditionalChinese.tap()
        app.navigationBars.buttons["Launch & Read"].tap()
        let filePicker = app.switches["Fix File Picker"]
        for _ in 0..<3 where !filePicker.isHittable { app.swipeUp() }
        XCTAssertTrue(filePicker.isHittable, app.debugDescription)
        filePicker.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let metadataURL = URL(fileURLWithPath: fixture)
            .appendingPathComponent("Home/Documents/Applications/Launch & Read.app/LCAppInfo.plist")
        let metadata = NSPredicate { _, _ in
            guard let data = try? Data(contentsOf: metadataURL),
                  let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
            else { return false }
            return values["helperProcessesSupport"] as? Bool == true &&
                values["fixFilePickerNew"] as? Bool == true &&
                values["LCSelectedLanguage"] as? String == "zh-Hant" &&
                values["LCTweakFolder"] as? String == "Guest Tweaks" &&
                values["isHidden"] as? Bool == true && values["isLocked"] as? Bool == true
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: metadata, object: nil)],
                                      timeout: 5), .completed)
        toggleSetting("app-hide", in: app)
        XCTAssertTrue(app.navigationBars["My Apps"].waitForExistence(timeout: 6))
        let visibleProtectedName = app.staticTexts.matching(identifier: "protected-app-Private-Launch & Read.app")
            .matching(NSPredicate(format: "label == %@", "Launch & Read")).firstMatch
        XCTAssertTrue(visibleProtectedName.waitForExistence(timeout: 6))
        let window = app.windows.firstMatch
        for _ in 0..<6 where !visibleProtectedName.isHittable {
            let below = visibleProtectedName.frame.midY > window.frame.midY
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: below ? 0.7 : 0.4)).press(
                forDuration: 0.1,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: below ? 0.4 : 0.7))
            )
        }
        XCTAssertTrue(visibleProtectedName.isHittable, app.debugDescription)
        visibleProtectedName.doubleTap()
        toggleSetting("app-lock", in: app)
        app.navigationBars.buttons["My Apps"].tap()
        XCTAssertTrue(target.waitForNonExistence(timeout: 6), app.debugDescription)
        app.tabBars.buttons["Settings"].tap()
        app.tabBars.buttons["Apps"].tap()
        for _ in 0..<6 where !card.isHittable {
            app.swipeDown()
        }
        XCTAssertTrue(card.waitForExistence(timeout: 8), app.debugDescription)
    }

    @MainActor
    private func toggleSetting(_ identifier: String, in app: XCUIApplication) {
        let toggle = app.switches[identifier]
        for _ in 0..<4 where !toggle.isHittable { app.swipeUp() }
        for _ in 0..<4 where !toggle.isHittable { app.swipeDown() }
        XCTAssertTrue(toggle.isHittable, app.debugDescription)
        let window = app.windows.firstMatch
        for _ in 0..<3 where toggle.frame.midY > window.frame.minY + window.frame.height * 0.8 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.73)).press(
                forDuration: 0.1,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            )
        }
        let control = toggle.switches.firstMatch
        if control.isHittable {
            control.tap()
        } else {
            toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap()
        }
    }

    @MainActor
    func testStrictHidingUsesTheAppCountToAuthenticate() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        let host = environment["LCM_STRICT_HIDING_HOST"]
        try XCTSkipUnless(host != nil || environment["LCM_BRIDGE_DYLIB"] != nil)
        let app: XCUIApplication
        if let host {
            app = XCUIApplication(bundleIdentifier: host)
            let guest = try XCTUnwrap(environment["LCM_STRICT_HIDING_GUEST"])
            app.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        } else {
            app = XCUIApplication()
            app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
            app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        }
        app.launch()
        XCTAssertTrue(app.navigationBars["My Apps"].waitForExistence(timeout: 10), app.debugDescription)

        let strict = app.switches["host-preference-strictHiding"]
        let signingPreference = app.switches["host-preference-dontSignNewApps"]
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<6 where !signingPreference.isHittable { app.swipeUp() }
        XCTAssertTrue(signingPreference.isHittable, app.debugDescription)
        XCTAssertFalse(strict.exists, app.debugDescription)
        app.tabBars.buttons["Apps"].tap()

        let count = app.staticTexts["protected-app-count"]
        for _ in 0..<8 where !count.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(count.isHittable, app.debugDescription)
        count.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        let placeholder = app.buttons["Unlock Hidden Apps"].firstMatch
        if environment["LCM_STRICT_HIDING_CANCEL_AUTH"] == "1" {
            let authentication = XCUIApplication(bundleIdentifier: "com.apple.LocalAuthenticationUIService")
            let cancel = authentication.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 10), authentication.debugDescription)
            cancel.tap()
            let concealed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: placeholder)
            XCTAssertEqual(XCTWaiter.wait(for: [concealed], timeout: 8), .completed)
            app.tabBars.buttons["Settings"].tap()
            for _ in 0..<6 where !signingPreference.isHittable { app.swipeUp() }
            XCTAssertTrue(signingPreference.isHittable, app.debugDescription)
            XCTAssertFalse(strict.exists, app.debugDescription)
            return
        }
        XCTAssertTrue(placeholder.waitForNonExistence(timeout: 8), app.debugDescription)
        let hidden = app.staticTexts["Hidden Apps"]
        XCTAssertTrue(hidden.waitForExistence(timeout: 8), app.debugDescription)
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<6 where !strict.isHittable { app.swipeUp() }
        XCTAssertTrue(strict.isHittable, app.debugDescription)
        if strict.value as? String != "1" {
            toggleSetting("host-preference-strictHiding", in: app)
        }
        XCTAssertEqual(strict.value as? String, "1")
        app.tabBars.buttons["Apps"].tap()

        for _ in 0..<8 where !count.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(count.isHittable, app.debugDescription)
        XCTAssertFalse(app.staticTexts["Hidden Apps"].exists)
        XCTAssertFalse(app.buttons["Unlock Hidden Apps"].firstMatch.exists)
        count.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        XCTAssertTrue(hidden.waitForExistence(timeout: 8), app.debugDescription)
        XCTAssertFalse(app.buttons["Conceal Protected Apps"].exists)
        for _ in 0..<4 where !count.isHittable { app.swipeUp() }
        count.tap(withNumberOfTaps: 3, numberOfTouches: 1)
        XCTAssertTrue(hidden.exists, app.debugDescription)
        app.tabBars.buttons["Settings"].tap()
        app.tabBars.buttons["Apps"].tap()
        XCTAssertFalse(hidden.exists)
        app.tabBars.buttons["Settings"].tap()
        for _ in 0..<6 where !strict.isHittable { app.swipeUp() }
        XCTAssertTrue(strict.isHittable, app.debugDescription)
        if strict.value as? String == "1" {
            toggleSetting("host-preference-strictHiding", in: app)
        }
        XCTAssertEqual(strict.value as? String, "0")
        app.tabBars.buttons["Apps"].tap()
        for _ in 0..<5 where !placeholder.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(placeholder.isHittable, app.debugDescription)
        app.tabBars.buttons["Settings"].tap()
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5) || app.state == .runningBackgroundSuspended)
        app.activate()
        for _ in 0..<6 where !signingPreference.isHittable { app.swipeUp() }
        XCTAssertTrue(signingPreference.isHittable, app.debugDescription)
        XCTAssertFalse(strict.exists, app.debugDescription)
    }

    @MainActor
    func testPrimaryHostExposesIPAFilePicker() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()

        let add = app.navigationBars["My Apps"].buttons["Add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.tap()
        let install = app.buttons["Install IPA File"]
        XCTAssertTrue(install.waitForExistence(timeout: 5))
        install.tap()
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 10))
        cancel.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertFalse(app.alerts["Review in LiveContainer"].exists)
        XCTAssertFalse(app.alerts["Install IPA?"].exists)
    }

    @MainActor
    func testCreateUnbindRebindAndRemoveDataContainer() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()

        let target = app.descendants(matching: .any)["Container Test"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        target.doubleTap()
        app.buttons["New Data Folder"].tap()
        let name = app.alerts.firstMatch.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        let suggestedName = try XCTUnwrap(name.value as? String)
        XCTAssertNotNil(UUID(uuidString: suggestedName))
        name.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        name.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: suggestedName.count) + "UI Test Container")
        XCTAssertEqual(name.value as? String, "UI Test Container")
        app.alerts.firstMatch.buttons["OK"].tap()

        let created = app.staticTexts["UI Test Container"]
        XCTAssertTrue(created.waitForExistence(timeout: 5))
        created.tap()
        XCTAssertTrue(app.staticTexts[suggestedName].exists)
        app.buttons["Unbind From App"].tap()
        XCTAssertTrue(app.buttons["New Data Folder"].waitForExistence(timeout: 5))
        XCTAssertFalse(created.exists)

        app.buttons["Select Unused Containers"].tap()
        XCTAssertTrue(created.waitForExistence(timeout: 5))
        created.tap()
        app.buttons["Done"].tap()
        XCTAssertTrue(app.buttons["New Data Folder"].waitForExistence(timeout: 5))
        XCTAssertTrue(created.exists)

        created.tap()
        let isolation = app.switches["container-isolate-app-group"]
        let override = app.switches["container-spoof-idfv"]
        XCTAssertTrue(isolation.waitForExistence(timeout: 5))
        let setDefault = app.buttons["Set As Default Container"]
        XCTAssertTrue(setDefault.exists)
        setDefault.tap()
        XCTAssertTrue(app.staticTexts["This is the default container"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["UI Test Container"].exists)
        isolation.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        override.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let vendor = app.textFields["container-idfv"]
        let generated = NSPredicate { _, _ in
            (vendor.value as? String).flatMap(UUID.init(uuidString:)) != nil
        }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: generated, object: vendor)],
                                      timeout: 5), .completed)
        app.buttons["Delete Data"].tap()
        let reset = app.alerts["Delete Data"]
        XCTAssertTrue(reset.waitForExistence(timeout: 5))
        reset.buttons["Cancel"].tap()
        app.buttons["Delete Data"].tap()
        reset.buttons["Delete"].tap()
        XCTAssertTrue(reset.waitForNonExistence(timeout: 5))
        XCTAssertTrue(vendor.exists)
        app.buttons["Remove Container"].tap()
        let confirmation = app.alerts["Remove Container"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Remove Container"].exists)
        app.buttons["Remove Container"].tap()
        confirmation.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["New Data Folder"].waitForExistence(timeout: 5))
        XCTAssertFalse(created.exists)
    }

    @MainActor
    func testAppSettingsSaveToHostAndRefreshCatalog() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()

        let target = app.descendants(matching: .any)["Launch & Read"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: 10))
        target.tap()
        let remark = app.textFields["app-remark"]
        XCTAssertFalse(remark.exists)
        target.doubleTap()
        XCTAssertTrue(remark.waitForExistence(timeout: 5))
        remark.tap()
        remark.typeText("Fixture remark")
        XCTAssertTrue(app.navigationBars.buttons["My Apps"].waitForExistence(timeout: 5))
        app.navigationBars.buttons["My Apps"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["Fixture remark"].firstMatch.waitForExistence(timeout: 5))
        target.press(forDuration: 1)
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(remark.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRuntimeCatalogAppearsInApps() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let library = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = library
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launchEnvironment["LCM_BRIDGE_EXPECT_CONTAINER"] = "sandbox"
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["app-Private-Launch & Read.app"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["app-Shared-Reader.app"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Hidden"].exists)
        app.tabBars.buttons["Settings"].tap()
        let diagnostics = app.buttons["settings-host-diagnostics"]
        for _ in 0..<6 where !diagnostics.isHittable { app.swipeUp() }
        XCTAssertTrue(diagnostics.isHittable, app.debugDescription)
        diagnostics.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Read only"))
            .firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.tabBars.buttons["Apps"].tap()
        let list = app.scrollViews.firstMatch
        let sharedRun = app.buttons["run-Shared-Reader.app"]
        for _ in 0..<5 where !sharedRun.isHittable { list.swipeUp() }
        XCTAssertTrue(sharedRun.isHittable, app.debugDescription)
        sharedRun.tap()
        XCTAssertTrue(app.alerts["Couldn’t Open App"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        let launchCard = app.staticTexts["Launch & Read"].firstMatch
        for _ in 0..<5 where !launchCard.isHittable { list.swipeDown() }
        XCTAssertTrue(launchCard.isHittable, app.debugDescription)
        launchCard.press(forDuration: 1)
        app.buttons["Sandbox"].tap()
        XCTAssertTrue(app.staticTexts["Sandbox"].exists)
        let run = app.buttons["run-Private-Launch & Read.app"]
        XCTAssertTrue(run.exists)
        run.tap()
        XCTAssertTrue(app.navigationBars["My Apps"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
        let lockedRun = app.buttons["run-locked-Shared-Locked.app"]
        if !lockedRun.exists { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(lockedRun.waitForExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testTweaksAndSettingsUseHostBridge() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let notificationsMarker = URL(fileURLWithPath: fixture).appendingPathComponent("notifications-cleared.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: notificationsMarker.path))
        defer { try? FileManager.default.removeItem(at: notificationsMarker) }
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()

        app.descendants(matching: .any).matching(identifier: "Tweaks").firstMatch.tap()
        let disabled = app.switches["tweak-toggle-Guest Tweaks.disabled"]
        XCTAssertTrue(disabled.waitForExistence(timeout: 5))
        disabled.tap()
        let enabled = app.switches["tweak-toggle-Guest Tweaks"]
        XCTAssertTrue(enabled.waitForExistence(timeout: 5))
        enabled.tap()
        XCTAssertTrue(disabled.waitForExistence(timeout: 5))

        app.descendants(matching: .any).matching(identifier: "Settings").firstMatch.tap()
        let preference = app.switches["host-preference-switchWithoutAsking"]
        for _ in 0..<4 where !preference.isHittable || preference.frame.midY > app.frame.maxY - 125 {
            app.swipeUp()
        }
        XCTAssertTrue(preference.isHittable)
        let original = try XCTUnwrap(preference.value as? String)
        let control = preference.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -24, dy: 0))
        control.tap()
        let changed = NSPredicate(format: "value != %@", original)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: preference)], timeout: 5), .completed)
        control.tap()
        let restored = NSPredicate(format: "value == %@", original)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: restored, object: preference)], timeout: 5), .completed)

        let clear = app.buttons["Clear Notifications"]
        for _ in 0..<4 where !clear.isHittable { app.swipeUp() }
        XCTAssertTrue(clear.isHittable)
        clear.tap()
        let notified = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: notificationsMarker.path)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [notified], timeout: 5), .completed)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }

    @MainActor
    func testTweakDeletionUsesHostBridge() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let file = URL(fileURLWithPath: fixture)
            .appendingPathComponent("Home/Documents/Tweaks/Delete Sample.dylib")
        try Data("fixture".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.descendants(matching: .any).matching(identifier: "Tweaks").firstMatch.tap()

        let row = app.staticTexts["Delete Sample.dylib"]
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        row.press(forDuration: 1)
        app.buttons["Delete"].firstMatch.tap()
        let removed = NSPredicate { _, _ in !FileManager.default.fileExists(atPath: file.path) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: removed, object: nil)],
                                      timeout: 5), .completed)
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), app.debugDescription)
    }

    @MainActor
    func testTweakImportUsesFilesAndHostBridge() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil && environment["LCM_TWEAK_PICKER_FILE"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let filename = try XCTUnwrap(environment["LCM_TWEAK_PICKER_FILE"])
        let destination = URL(fileURLWithPath: fixture)
            .appendingPathComponent("Home/Documents/Tweaks").appendingPathComponent(filename)
        XCTAssertFalse(FileManager.default.fileExists(atPath: destination.path))
        defer { try? FileManager.default.removeItem(at: destination) }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.descendants(matching: .any).matching(identifier: "Tweaks").firstMatch.tap()
        app.navigationBars["Tweaks"].buttons["Add"].tap()
        app.buttons["Import Tweak"].firstMatch.tap()

        let filenameStem = (filename as NSString).deletingPathExtension
        let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH %@", filenameStem)).firstMatch
        if !file.waitForExistence(timeout: 3) {
            let browse = app.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 2) { browse.tap() }
            let localStorage = app.cells["DOC.sidebar.item.On My iPhone"]
            if localStorage.waitForExistence(timeout: 2) { localStorage.tap() }
            let provider = app.cells["LiveContainer, Container"]
            if provider.waitForExistence(timeout: 3) {
                provider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
            }
            if !file.waitForExistence(timeout: 3) {
                let search = app.searchFields.firstMatch
                guard search.waitForExistence(timeout: 5) else {
                    XCTFail(app.debugDescription)
                    return
                }
                search.tap()
                search.typeText("\(filenameStem)\n")
            }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10), app.debugDescription)
        file.tap()
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2) { open.tap() }

        let imported = app.switches["tweak-toggle-\(filename)"]
        XCTAssertTrue(imported.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
    }

    @MainActor
    func testUnusedDataCleanupRequiresConfirmation() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let data = URL(fileURLWithPath: fixture).appendingPathComponent("Bulk/Home/Documents/Data/Application")
        let orphan = data.appendingPathComponent("Orphan")
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))
        defer { try? FileManager.default.createDirectory(at: orphan, withIntermediateDirectories: false) }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let cleanup = app.buttons["Clean Unused Data Folders"]
        let review = app.alerts["Clean Unused Data Folders"]
        cleanup.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5), app.debugDescription)
        review.buttons["Cancel"].tap()
        XCTAssertTrue(FileManager.default.fileExists(atPath: orphan.path))

        cleanup.tap()
        XCTAssertTrue(review.waitForExistence(timeout: 5), app.debugDescription)
        review.buttons["Delete"].tap()
        let completion = app.alerts["Cleanup Complete"]
        XCTAssertTrue(completion.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.appendingPathComponent("HiddenData").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.appendingPathComponent("SharedData").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: data.appendingPathComponent("ActiveData").path))
    }

    @MainActor
    func testMoveDanglingFoldersReportsConflict() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let root = URL(fileURLWithPath: fixture).appendingPathComponent("Migration")
        let source = root.appendingPathComponent("Group/LiveContainer")
        let destination = root.appendingPathComponent("Home/Documents")
        let files = FileManager.default
        let moved = ["Data/Application/Move", "Tweaks/Loose"]
        defer {
            for name in moved {
                try? files.moveItem(at: destination.appendingPathComponent(name), to: source.appendingPathComponent(name))
            }
        }

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let move = app.buttons["Move Dangling Folders Out of App Group"]
        XCTAssertTrue(move.waitForExistence(timeout: 5), app.debugDescription)
        move.tap()
        let result = app.alerts["Move Incomplete"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription)
        for name in moved {
            XCTAssertTrue(files.fileExists(atPath: destination.appendingPathComponent(name).path))
            XCTAssertFalse(files.fileExists(atPath: source.appendingPathComponent(name).path))
        }
        for name in ["Data/Application/Conflict", "Data/Application/Bound", "Tweaks/Keep.disabled"] {
            XCTAssertTrue(files.fileExists(atPath: source.appendingPathComponent(name).path))
        }
    }

    @MainActor
    func testKeychainCleanupRequiresConfirmationAndReportsSecurityErrors() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let marker = URL(fileURLWithPath: fixture).appendingPathComponent("keychain-cleanup.txt")
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let cleanup = app.buttons["Clean Up Keychain"]
        XCTAssertTrue(cleanup.waitForExistence(timeout: 5))
        cleanup.tap()
        let confirmation = app.alerts["Clean Up Keychain"]
        XCTAssertTrue(confirmation.buttons["Cancel"].waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))

        cleanup.tap()
        confirmation.buttons["Delete"].tap()
        let error = app.alerts["Couldn’t Finish Keychain Cleanup"]
        XCTAssertTrue(error.staticTexts["Some Keychain items could not be deleted. Security error codes -34018."].waitForExistence(timeout: 5))
        XCTAssertEqual(try String(contentsOf: marker, encoding: .utf8), "clear")
    }

    @MainActor
    func testDataManagementFoldersOpenFilza() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let root = URL(fileURLWithPath: fixture)

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let openBundle = app.buttons["open-data-folder-bundle"]
        if !openBundle.isHittable { app.swipeUp() }
        XCTAssertTrue(openBundle.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Private Container"].exists)
        XCTAssertTrue(app.staticTexts["App Group Container"].exists)
        XCTAssertTrue(app.staticTexts["LiveContainer Bundle"].exists)
        XCTAssertTrue(app.buttons["copy-data-folder-bundle"].exists)
        openBundle.tap()

        let route = try String(contentsOf: root.appendingPathComponent("filza-route.txt"), encoding: .utf8)
        let items = URLComponents(string: route)?.queryItems
        let encoded = try XCTUnwrap(items?.first { $0.name == "open-url" }?.value)
        let target = try XCTUnwrap(Data(base64Encoded: encoded))
        let targetPath = URLComponents(string: String(decoding: target, as: UTF8.self))?.path
        XCTAssertEqual(targetPath, root.appendingPathComponent("Folders/LiveContainer #1.app").path + "/.")
    }

    @MainActor
    func testClearCachesRequiresConfirmation() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let root = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"]))
            .appendingPathComponent("Bulk/Home")
        let hostCache = root.appendingPathComponent("Library/Caches/Nested/marker")
        let guestCache = root.appendingPathComponent("Documents/Data/Application/PrivateCache/Library/Caches/Nested/marker")
        let activeCache = root.appendingPathComponent("Documents/Data/Application/ActiveData/Library/Caches/Nested/marker")

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = environment["LCM_BRIDGE_FIXTURE"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let clean = app.buttons["Clean Caches"]
        XCTAssertTrue(clean.waitForExistence(timeout: 5))
        clean.tap()
        let alert = app.alerts["Clean Caches"]
        XCTAssertTrue(alert.buttons["Cancel"].waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(FileManager.default.fileExists(atPath: hostCache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: guestCache.path))

        clean.tap()
        alert.buttons["Delete"].tap()
        XCTAssertTrue(alert.staticTexts["Cleared 5 cache folders. Some caches could not be cleared."].waitForExistence(timeout: 5))
        XCTAssertFalse(FileManager.default.fileExists(atPath: hostCache.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: guestCache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: activeCache.path))
    }

    @MainActor
    func testTemporaryFileCleanupRequiresConfirmation() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let home = URL(fileURLWithPath: fixture).appendingPathComponent("Bulk/Home")
        let root = home.appendingPathComponent("tmp")
        let item = root.appendingPathComponent("Nested/data")
        let outside = home.appendingPathComponent("Documents/keep")
        XCTAssertTrue(FileManager.default.fileExists(atPath: item.path))

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let clean = app.buttons["Clean Temporary Files"]
        XCTAssertTrue(clean.waitForExistence(timeout: 5))
        clean.tap()
        let alert = app.alerts["Clean Temporary Files"]
        XCTAssertTrue(alert.buttons["Cancel"].waitForExistence(timeout: 5))
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(FileManager.default.fileExists(atPath: item.path))

        clean.tap()
        alert.buttons["Delete"].tap()
        XCTAssertTrue(alert.staticTexts["Temporary files removed."].waitForExistence(timeout: 5))
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: outside.path))
    }

    @MainActor
    func testClearIconCacheUsesHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let apps = URL(fileURLWithPath: fixture).appendingPathComponent("Bulk/Home/Documents/Applications")
        let bundle = apps.appendingPathComponent("IconVisible.app")
        let cache = bundle.appendingPathComponent("LCAppIconLight.png")
        let original = bundle.appendingPathComponent("AppIcon.png")
        let hidden = apps.appendingPathComponent("IconHidden.app/LCAppIconLight.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: cache.path))

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let clear = app.buttons["Clear Icon Cache"]
        XCTAssertTrue(clear.waitForExistence(timeout: 5))
        clear.tap()
        let removed = NSPredicate { _, _ in !FileManager.default.fileExists(atPath: cache.path) }
        expectation(for: removed, evaluatedWith: nil)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: original.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: hidden.path))
    }

    @MainActor
    func testAppGroupTransferRoundTrip() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        let root = URL(fileURLWithPath: fixture).appendingPathComponent("Migration")
        let source = root.appendingPathComponent("Home/Documents/Data/AppGroup/group.fixture/state.bin")
        let target = root.appendingPathComponent("Group/LiveContainer/Data/AppGroup/group.fixture/state.bin")
        let original = try Data(contentsOf: source)

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["Data Management"].tap()
        let moveToShared = app.buttons["Move Private App Group to Shared Documents Folder"]
        XCTAssertTrue(moveToShared.waitForExistence(timeout: 5), app.debugDescription)
        moveToShared.tap()
        let result = app.alerts["App Group Transfer"]
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(try Data(contentsOf: target), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        result.buttons["OK"].tap()

        app.buttons["Move Shared App Group Files to Private Documents Folder"].tap()
        XCTAssertTrue(result.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertEqual(try Data(contentsOf: source), original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))
    }

    @MainActor
    func testTweakSigningShowsProgressAndFailure() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()
        app.tabBars.buttons["Tweaks"].tap()
        let sign = app.navigationBars["Tweaks"].buttons["Sign"]
        XCTAssertFalse(sign.exists)
        app.terminate()

        app.launchEnvironment["LCM_TEST_TWEAK_SIGNING"] = "failed"
        app.launch()
        app.tabBars.buttons["Tweaks"].tap()
        XCTAssertTrue(sign.waitForExistence(timeout: 5), app.debugDescription)
        sign.tap()
        let progress = app.descendants(matching: .any)["tweak-signing-progress"].firstMatch
        XCTAssertTrue(progress.waitForExistence(timeout: 2), app.debugDescription)
        let failure = app.alerts["Couldn’t Sign Tweaks"]
        XCTAssertTrue(failure.waitForExistence(timeout: 6), app.debugDescription)
        failure.buttons["OK"].tap()
        XCTAssertTrue(sign.exists)
        XCTAssertFalse(progress.exists)
    }

    @MainActor
    func testMultitaskAutoLaunchPersistsInHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()
        app.descendants(matching: .any).matching(identifier: "Settings").firstMatch.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Multitask Mode allows you")).firstMatch.exists)
        app.buttons["Multitask"].tap()
        let autoLaunch = app.switches["host-multitask-autoLaunch"]
        XCTAssertTrue(autoLaunch.waitForExistence(timeout: 5))
        let launchValue = try XCTUnwrap(autoLaunch.value as? String)
        autoLaunch.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -24, dy: 0)).tap()
        let updated = NSPredicate(format: "value != %@", launchValue)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updated, object: autoLaunch)], timeout: 5), .completed)
        app.navigationBars["Multitask"].buttons["Settings"].tap()
        app.buttons["Multitask"].tap()
        XCTAssertTrue(autoLaunch.waitForExistence(timeout: 5))
        XCTAssertNotEqual(autoLaunch.value as? String, launchValue)
    }

    @MainActor
    func testMultitaskRestartFollowsSkipTerminatedScreen() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])
        app.launch()
        app.descendants(matching: .any).matching(identifier: "Settings").firstMatch.tap()
        app.buttons["Multitask"].tap()

        let skip = app.switches["host-multitask-skipTerminatedScreen"]
        let restart = app.switches["host-multitask-restartTerminatedApp"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        let skipControl = skip.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -24, dy: 0))
        if skip.value as? String == "1" {
            skipControl.tap()
        }
        XCTAssertTrue(restart.waitForNonExistence(timeout: 5))

        skipControl.tap()
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        let initialValue = try XCTUnwrap(restart.value as? String)
        restart.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            .withOffset(CGVector(dx: -24, dy: 0)).tap()
        let updated = NSPredicate(format: "value != %@", initialValue)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: updated, object: restart)], timeout: 5),
                       .completed)

        app.navigationBars["Multitask"].buttons["Settings"].tap()
        app.buttons["Multitask"].tap()
        XCTAssertTrue(restart.waitForExistence(timeout: 5))
        XCTAssertNotEqual(restart.value as? String, initialValue)
    }
}
