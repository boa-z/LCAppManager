import XCTest

final class GuestInstallerSmokeTests: XCTestCase {
    @MainActor
    func testNewInstallsUseHostSigningPreference() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_INSTALL_SIGNING_HOST"] != nil)
        continueAfterFailure = false
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_INSTALL_SIGNING_HOST"]))
        let manager = try XCTUnwrap(environment["LCM_INSTALL_SIGNING_MANAGER"])
        let applications = URL(fileURLWithPath: try XCTUnwrap(environment["LCM_INSTALL_SIGNING_APPLICATIONS"]))
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let settings = host.tabBars.buttons["Settings"]
        let apps = host.tabBars.buttons["Apps"]
        let setting = host.switches["host-preference-dontSignNewApps"]
        settings.tap()
        revealSigningPreference(setting, in: host)
        XCTAssertEqual(setting.label, "Don’t Sign New Apps")
        XCTAssertEqual(setting.value as? String, "0")
        changeSigningPreference(setting, to: "1", in: host)
        host.terminate()
        host.launch()
        settings.tap()
        revealSigningPreference(setting, in: host)
        XCTAssertEqual(setting.value as? String, "1")

        apps.tap()
        try installSigningFixture(named: "Unsigned Install Probe", identifier: "test.lcmanager.unsigned-install-probe",
                                  in: host, applications: applications, skipSigning: true)
        settings.tap()
        revealSigningPreference(setting, in: host)
        changeSigningPreference(setting, to: "0", in: host)
        apps.tap()
        try installSigningFixture(named: "Standard Install Probe", identifier: "test.lcmanager.standard-install-probe",
                                  in: host, applications: applications, skipSigning: false)
    }

    @MainActor
    private func revealSigningPreference(_ setting: XCUIElement, in host: XCUIApplication) {
        for _ in 0..<6 where !setting.isHittable { host.swipeUp() }
        XCTAssertTrue(setting.isHittable, host.debugDescription)
    }

    @MainActor
    private func changeSigningPreference(_ setting: XCUIElement, to value: String, in host: XCUIApplication) {
        let window = host.windows.firstMatch
        for _ in 0..<3 where setting.frame.midY > window.frame.minY + window.frame.height * 0.8 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.74)).press(
                forDuration: 0.1,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            )
        }
        setting.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let changed = NSPredicate(format: "value == %@", value)
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: changed, object: setting)], timeout: 8),
                       .completed, host.debugDescription)
    }

    @MainActor
    private func installSigningFixture(named name: String, identifier: String, in host: XCUIApplication,
                                       applications: URL, skipSigning: Bool) throws {
        host.navigationBars["My Apps"].buttons["Add"].tap()
        host.buttons["Install IPA File"].tap()
        let file = host.cells.containing(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        if !file.waitForExistence(timeout: 4) {
            let browse = host.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 3) { browse.tap() }
            let search = host.navigationBars["FullDocumentManagerViewControllerNavigationBar"].searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText(name)
            let localScope = host.buttons["On My iPhone"].firstMatch
            if localScope.waitForExistence(timeout: 3) { localScope.tap() }
            let nameFilter = host.cells.containing(NSPredicate(format: "label CONTAINS %@", "Name Contains")).firstMatch
            if nameFilter.isHittable { nameFilter.tap() }
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.tap()
        let install = host.alerts["Install IPA?"].buttons["Install"]
        XCTAssertTrue(install.waitForExistence(timeout: 10))
        install.tap()
        let path = applications.appendingPathComponent("\(identifier).app/LCAppInfo.plist")
        let installed = NSPredicate { _, _ in FileManager.default.fileExists(atPath: path.path) }
        XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: installed, object: nil)], timeout: 15),
                       .completed, host.debugDescription)
        let metadata = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: path),
                                                                              format: nil) as? [String: Any])
        XCTAssertEqual(metadata["dontSign"] as? Bool ?? false, skipSigning)
        XCTAssertNotNil(metadata["installationDate"] as? Date)
        XCTAssertGreaterThan(metadata["LCPatchRevision"] as? Int ?? 0, 0)
    }

    @MainActor
    func testReplaceVisiblePrivateCopyInRunningGuest() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_REPLACEMENT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_REPLACEMENT_HOST"]))
        let archive = try XCTUnwrap(environment["LCM_REPLACEMENT_ARCHIVE"])
        let directory = try XCTUnwrap(environment["LCM_REPLACEMENT_DIRECTORY"])
        let version = try XCTUnwrap(environment["LCM_REPLACEMENT_VERSION"])
        host.activate()

        let status = host.staticTexts["connection-message"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "Connected to LiveContainer")
        let app = host.buttons.containing(NSPredicate(format: "identifier CONTAINS %@", "app-Private-\(directory)")).firstMatch
        XCTAssertTrue(app.exists)
        XCTAssertFalse(app.label.contains("Private · \(version)"))
        let count = host.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Apps: ")).firstMatch.label

        host.navigationBars["My Apps"].buttons["Add"].tap()
        host.buttons["Install IPA File"].tap()
        let file = host.cells.containing(NSPredicate(format: "label BEGINSWITH %@", archive)).firstMatch
        if !file.waitForExistence(timeout: 4) {
            let browse = host.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 3) { browse.tap() }
            let search = host.navigationBars["FullDocumentManagerViewControllerNavigationBar"].searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText("\(archive)\n")
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.tap()
        let confirmation = host.alerts["Install IPA?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.buttons["Install"].tap()

        let choices = host.alerts["Installation"]
        XCTAssertTrue(choices.buttons["Install as New App"].waitForExistence(timeout: 10))
        choices.buttons[directory].tap()
        let expectedVersion = NSPredicate(format: "label CONTAINS %@", "Private · \(version)")
        let updated = XCTNSPredicateExpectation(predicate: expectedVersion, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 15), .completed)
        XCTAssertTrue(host.staticTexts[count].exists)
    }
}
