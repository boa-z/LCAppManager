import XCTest

final class HostAboutGuestSmokeTests: XCTestCase {
    @MainActor
    func testAboutShowsRunningHostVersion() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_ABOUT_HOST"] != nil)
        let hostID = try XCTUnwrap(environment["LCM_ABOUT_HOST"])
        let host = XCUIApplication(bundleIdentifier: hostID)
        let guest = try XCTUnwrap(environment["LCM_ABOUT_GUEST"])
        let version = try XCTUnwrap(environment["LCM_ABOUT_VERSION"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let settings = host.descendants(matching: .any).matching(identifier: "Settings").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), host.debugDescription)
        settings.tap()
        XCTAssertTrue(host.navigationBars["Settings"].waitForExistence(timeout: 5), host.debugDescription)

        let checksLauncherSection = environment["LCM_ABOUT_LAUNCHER_SECTION"] == "1"
        let original = host.buttons["Open Original LiveContainer"]
        if checksLauncherSection {
            XCTAssertFalse(original.isHittable)
        }
        let versionRow = host.staticTexts["host-version"]
        for _ in 0..<7 where !versionRow.isHittable { host.swipeUp() }
        XCTAssertTrue(versionRow.exists, host.debugDescription)
        XCTAssertEqual(versionRow.label, "Version \(version)")
        for name in ["LiveContainer/LiveContainer", "khanhduytran0", "Huge_Black"] {
            let link = host.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(link.exists, host.debugDescription)
        }

        if checksLauncherSection {
            continueAfterFailure = false
            for _ in 0..<7 where !original.isHittable { host.swipeUp() }
            XCTAssertTrue(original.isHittable, host.debugDescription)
            let diagnostics = host.buttons["Host Diagnostics"]
            XCTAssertTrue(diagnostics.isHittable, host.debugDescription)
            XCTAssertTrue(versionRow.isHittable, host.debugDescription)
            XCTAssertLessThan(versionRow.frame.minY, diagnostics.frame.minY)
            XCTAssertLessThan(diagnostics.frame.minY, original.frame.minY)
            diagnostics.tap()
            XCTAssertTrue(host.navigationBars["Host diagnostics"].waitForExistence(timeout: 5), host.debugDescription)
            host.buttons["Done"].tap()
            original.tap()
            let confirmation = host.alerts["Open Original LiveContainer?"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5), host.debugDescription)
            confirmation.buttons["Cancel"].tap()
            XCTAssertTrue(confirmation.waitForNonExistence(timeout: 5), host.debugDescription)
            XCTAssertTrue(original.isHittable, host.debugDescription)
        }

        if environment["LCM_ABOUT_DEVELOPER_SETTINGS"] == "1" {
            continueAfterFailure = false
            let setting = host.switches["host-developer-keepSelectedWhenQuit"]
            XCTAssertFalse(setting.exists)
            host.swipeUp()
            versionRow.tap(withNumberOfTaps: 4, numberOfTouches: 1)
            let revealedTooEarly = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: setting)
            revealedTooEarly.isInverted = true
            wait(for: [revealedTooEarly], timeout: 1)
            versionRow.tap(withNumberOfTaps: 5, numberOfTouches: 1)
            for _ in 0..<5 where !setting.isHittable { host.swipeUp() }
            XCTAssertTrue(setting.exists, host.debugDescription)
            let startingValue = try XCTUnwrap(setting.value as? String)
            let toggle = setting.switches.firstMatch
            if toggle.isHittable { toggle.tap() }
            else { setting.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap() }
            XCTAssertNotEqual(setting.value as? String, startingValue)
            if toggle.isHittable { toggle.tap() }
            else { setting.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap() }
            XCTAssertEqual(setting.value as? String, startingValue)
            let reset = host.buttons["Reset Symbol Offsets"]
            for _ in 0..<4 where !reset.isHittable { host.swipeUp() }
            XCTAssertTrue(reset.exists, host.debugDescription)
            reset.tap()
            XCTAssertFalse(host.alerts["Couldn’t Update Setting"].exists)
        }

        if let destination = environment["LCM_ABOUT_BUNDLE_EXPORT"] {
            let bundle = URL(fileURLWithPath: destination, isDirectory: true)
            let export = host.buttons["Export Main Bundle"]
            XCTAssertFalse(FileManager.default.fileExists(atPath: bundle.path))
            for _ in 0..<5 where !export.isHittable { host.swipeUp() }
            XCTAssertTrue(export.isHittable, host.debugDescription)
            XCTAssertFalse(host.buttons["Show FLEX Overlay"].isEnabled)
            export.tap()
            waitForExport(at: bundle.path)
            let info = try NSDictionary(contentsOf: bundle.appendingPathComponent("Info.plist"), error: ())
            XCTAssertEqual(info["CFBundleIdentifier"] as? String, hostID)
            export.tap()
            let duplicate = host.alerts["Export Unavailable"]
            XCTAssertTrue(duplicate.staticTexts["A file with this name already exists in LiveContainer’s Documents folder."]
                .waitForExistence(timeout: 5))
            duplicate.buttons["OK"].tap()
        }
        if let destination = environment["LCM_ABOUT_DYLD_EXPORT"] {
            let export = host.buttons["Export Dyld"]
            for _ in 0..<5 where !export.isHittable { host.swipeUp() }
            XCTAssertTrue(export.isHittable, host.debugDescription)
            XCTAssertFalse(FileManager.default.fileExists(atPath: destination))
            export.tap()
            waitForExport(at: destination)
            let bytes = try Data(contentsOf: URL(fileURLWithPath: destination))
            XCTAssertGreaterThan(bytes.count, 32)
        }
        if environment["LCM_ABOUT_NO_SIDESTORE_GROUP"] == "1" {
            let reset = host.buttons["Nuke SideStore"]
            for _ in 0..<5 where !reset.exists { host.swipeUp() }
            XCTAssertTrue(reset.exists, host.debugDescription)
            XCTAssertFalse(reset.isEnabled)
        }
        if let fixturePath = environment["LCM_ABOUT_SIDESTORE_RESET_FIXTURE"] {
            checkSideStoreReset(in: host, fixturePath: fixturePath)
        }
        if let documents = environment["LCM_ABOUT_CERTIFICATE_EXPORT_FIXTURE"] {
            try checkCertificateExport(in: host, documentsPath: documents)
        }
    }

    @MainActor
    private func checkCertificateExport(in host: XCUIApplication, documentsPath: String) throws {
        let documents = URL(fileURLWithPath: documentsPath, isDirectory: true)
        let expected = [
            "embedded.mobileprovision": "synthetic-profile",
            "cert.p12": "synthetic-not-a-certificate",
            "pass.txt": "fixture-password"
        ]
        let export = host.buttons["Export Cert"]
        for _ in 0..<5 where !export.isHittable { host.swipeDown() }
        XCTAssertTrue(export.isHittable, host.debugDescription)
        export.tap()
        let confirmation = host.alerts["Export Cert"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        for name in expected.keys {
            XCTAssertFalse(FileManager.default.fileExists(atPath: documents.appendingPathComponent(name).path))
        }
        export.tap()
        confirmation.buttons["Export"].tap()
        let result = host.alerts["Certificate Export"]
        XCTAssertTrue(result.waitForExistence(timeout: 8), host.debugDescription)
        for (name, value) in expected {
            let file = documents.appendingPathComponent(name)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), value)
        }
    }

    @MainActor
    private func checkSideStoreReset(in host: XCUIApplication, fixturePath: String) {
        let fixture = URL(fileURLWithPath: fixturePath, isDirectory: true)
        let files = FileManager.default
        let marker = fixture.appendingPathComponent("LiveContainer/sidestore-reset-test-marker")
        let targets = ["Database", "Apps"].map { fixture.appendingPathComponent($0).path }
        guard files.fileExists(atPath: marker.path), targets.allSatisfy({ files.fileExists(atPath: $0) }) else {
            XCTFail("The disposable SideStore reset fixture is missing")
            return
        }
        let reset = host.buttons["Nuke SideStore"]
        for _ in 0..<5 where !reset.isHittable { host.swipeDown() }
        XCTAssertTrue(reset.isHittable, host.debugDescription)
        XCTAssertTrue(reset.isEnabled)
        reset.tap()
        let confirmation = host.alerts["Nuke SideStore"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(targets.allSatisfy { files.fileExists(atPath: $0) })
        reset.tap()
        confirmation.buttons["Delete"].tap()
        let result = host.alerts["SideStore Reset"]
        XCTAssertTrue(result.staticTexts["SideStore’s Database and Apps folders were cleared."].waitForExistence(timeout: 8))
        XCTAssertFalse(targets.contains { files.fileExists(atPath: $0) })
        XCTAssertTrue(files.fileExists(atPath: marker.path))
    }

    private func waitForExport(at path: String) {
        let published = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            FileManager.default.fileExists(atPath: path)
        }, object: nil)
        wait(for: [published], timeout: 10)
    }
}
