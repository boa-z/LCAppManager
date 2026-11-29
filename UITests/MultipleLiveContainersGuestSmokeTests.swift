import XCTest

final class MultipleLiveContainersGuestSmokeTests: XCTestCase {
    @MainActor
    func testSecondaryHostUsesNativeTabsAndRejectsInstallLinks() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_SECONDARY_HOST"] != nil)
        guard #available(iOS 16.4, *) else { throw XCTSkip("Opening URLs requires iOS 16.4.") }
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_SECONDARY_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_MULTIPLE_GUEST"])
        let scheme = try XCTUnwrap(environment["LCM_SECONDARY_SCHEME"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let apps = host.navigationBars["My Apps"]
        XCTAssertTrue(apps.waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertTrue(apps.buttons["apps-help"].waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertFalse(apps.buttons["Add"].exists)
        let tabs = host.tabBars
        XCTAssertTrue(tabs.buttons["Apps"].exists)
        XCTAssertTrue(tabs.buttons["Settings"].exists)
        XCTAssertFalse(tabs.buttons["Sources"].exists)
        XCTAssertFalse(tabs.buttons["Tweaks"].exists)
        XCTAssertTrue(host.staticTexts["Manage apps in the primary LiveContainer"].exists)

        for route in ["install", "source"] {
            var link = URLComponents()
            link.scheme = scheme
            link.host = route
            link.queryItems = [URLQueryItem(name: "url", value: "https://fixture.invalid/test.ipa")]
            host.open(try XCTUnwrap(link.url))
            let alert = host.alerts["Error"]
            XCTAssertTrue(alert.staticTexts["Manage apps in the primary LiveContainer"].waitForExistence(timeout: 8),
                          host.debugDescription)
            alert.buttons["OK"].tap()
            XCTAssertTrue(apps.exists)
        }
    }

    @MainActor
    func testPriorityAndInstallationOptionsPersistInHost() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_MULTIPLE_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_MULTIPLE_HOST"]))
        host.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_MULTIPLE_GUEST"])]
        host.launch()
        openMultipleLiveContainers(in: host)

        let install = host.buttons["install-livecontainer2"]
        XCTAssertTrue(install.waitForExistence(timeout: 5), host.debugDescription)
        XCTAssertEqual(install.value as? String, "Installed")
        install.tap()
        let confirmation = host.alerts["Install Another LiveContainer"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), host.debugDescription)
        confirmation.buttons["Cancel"].tap()

        let handles = host.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder"))
        guard handles.count == 2 else {
            XCTFail(host.debugDescription)
            return
        }
        let originalFirst = handles.element(boundBy: 0).label
        moveSecondInstanceToTop(handles)
        XCTAssertNotEqual(handles.element(boundBy: 0).label, originalFirst)
        let gameCategory = host.switches["Set Category as Game"]
        let gameMode = host.switches["Allow Game Mode"]
        let initialCategory = try XCTUnwrap(gameCategory.value as? String)
        let initialMode = try XCTUnwrap(gameMode.value as? String)
        gameCategory.switches.firstMatch.tap()
        gameMode.switches.firstMatch.tap()
        XCTAssertNotEqual(gameCategory.value as? String, initialCategory)
        XCTAssertNotEqual(gameMode.value as? String, initialMode)

        host.terminate()
        host.launch()
        openMultipleLiveContainers(in: host)
        XCTAssertNotEqual(handles.element(boundBy: 0).label, originalFirst)
        XCTAssertNotEqual(gameCategory.value as? String, initialCategory)
        XCTAssertNotEqual(gameMode.value as? String, initialMode)
        gameCategory.switches.firstMatch.tap()
        gameMode.switches.firstMatch.tap()
        XCTAssertEqual(gameCategory.value as? String, initialCategory)
        XCTAssertEqual(gameMode.value as? String, initialMode)

        if environment["LCM_MULTIPLE_TRY_ARCHIVE"] == "1" {
            install.tap()
            confirmation.buttons["Continue"].tap()
            let failure = host.alerts["Error"]
            if let expected = environment["LCM_MULTIPLE_ARCHIVE_ERROR"] {
                XCTAssertTrue(failure.waitForExistence(timeout: 15), host.debugDescription)
                XCTAssertTrue(failure.staticTexts[expected].exists, failure.debugDescription)
                return
            }
            let share = host.otherElements["ActivityListView"]
            for _ in 0..<15 {
                if failure.waitForExistence(timeout: 1) || share.exists { break }
            }
            XCTAssertFalse(failure.exists, failure.debugDescription)
            XCTAssertTrue(share.exists, host.debugDescription)
        }
    }

    @MainActor
    private func moveSecondInstanceToTop(_ handles: XCUIElementQuery) {
        let first = handles.element(boundBy: 0)
        let second = handles.element(boundBy: 1)
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(
            forDuration: 0.5,
            thenDragTo: first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)),
            withVelocity: .slow,
            thenHoldForDuration: 0.5
        )
    }

    @MainActor
    private func openMultipleLiveContainers(in host: XCUIApplication) {
        let settings = host.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), host.debugDescription)
        settings.tap()
        host.buttons["Multiple LiveContainers"].tap()
        XCTAssertTrue(host.navigationBars["Multiple LiveContainers"].waitForExistence(timeout: 5))
    }
}
