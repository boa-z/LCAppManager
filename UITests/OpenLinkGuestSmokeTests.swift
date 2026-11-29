import XCTest

final class OpenLinkGuestSmokeTests: XCTestCase {
    @MainActor
    func testBuiltInSideStoreReplacesHelpAndLaunches() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BUILT_IN_SIDESTORE_RECEIPT"] != nil)
        let receipt = try XCTUnwrap(environment["LCM_BUILT_IN_SIDESTORE_RECEIPT"])
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_OPEN_LINK_HOST"]))
        host.launch()
        let toolbar = host.navigationBars["My Apps"]
        let store = toolbar.buttons["apps-built-in-sidestore"]
        guard store.waitForExistence(timeout: 10) else {
            XCTFail(host.debugDescription)
            return
        }
        XCTAssertFalse(toolbar.buttons["apps-help"].exists)
        store.tap()
        XCTAssertTrue(host.staticTexts[receipt].waitForExistence(timeout: 15), host.debugDescription)
    }

    @MainActor
    func testOpenLinkUsesItsOwnToolbarButton() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_HOST"] != nil)
        let host = try openManager(environment)
        let toolbar = host.navigationBars["My Apps"]
        XCTAssertTrue(toolbar.buttons["apps-help"].waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertFalse(toolbar.buttons["host-diagnostics"].exists)
        XCTAssertFalse(toolbar.buttons["refresh"].exists)
        let open = toolbar.buttons["open-guest-link"]
        XCTAssertTrue(open.exists, host.debugDescription)
        open.tap()
        let prompt = host.alerts["Enter URL or URL Scheme"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 5), host.debugDescription)
        prompt.buttons["Cancel"].tap()
        XCTAssertTrue(open.waitForExistence(timeout: 5))
    }

    @MainActor
    func testClassicSharedLinksReachTheSameSecondaryGuest() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_SHARED_SECONDARY"] != nil)
        let host = try openManager(environment)
        let secondary = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_OPEN_LINK_SHARED_SECONDARY"]))
        let activeName = try XCTUnwrap(environment["LCM_OPEN_LINK_SHARED_ACTIVE"])
        let firstLink = try XCTUnwrap(environment["LCM_OPEN_LINK_GUEST_URL"])
        let nextLink = try XCTUnwrap(environment["LCM_OPEN_LINK_SHARED_NEXT_URL"])
        let runActive = host.buttons["Run \(activeName)"]
        let minimize = host.images["Rectangle Stack With A Minus Badge"].firstMatch
        XCTAssertTrue(runActive.waitForExistence(timeout: 10), host.debugDescription)
        runActive.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 10), host.debugDescription)
        minimize.tap()

        submit(firstLink, in: host)
        XCTAssertTrue(secondary.wait(for: .runningForeground, timeout: 12), host.debugDescription)
        expectReceipt(firstLink, in: secondary)
        let process = secondary.staticTexts["received-fixture-process"]
        XCTAssertTrue(process.exists)
        let originalProcess = process.label

        host.activate()
        submit(nextLink, in: host)
        XCTAssertTrue(secondary.wait(for: .runningForeground, timeout: 12), host.debugDescription)
        expectReceipt(nextLink, in: secondary)
        XCTAssertEqual(process.label, originalProcess)
        XCTAssertEqual(secondary.staticTexts["received-fixture-count"].label, "2")
    }

    @MainActor
    func testManuallyOpensGuestLink() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_GUEST_URL"] != nil)
        let host = try openManager(environment)
        let link = try XCTUnwrap(environment["LCM_OPEN_LINK_GUEST_URL"])
        submit(link, in: host)
        if environment["LCM_OPEN_LINK_CANCEL_AUTH"] == "1" {
            let authentication = XCUIApplication(bundleIdentifier: "com.apple.LocalAuthenticationUIService")
            let cancel = authentication.buttons["Cancel"].firstMatch
            guard cancel.waitForExistence(timeout: 10) else {
                XCTFail(authentication.debugDescription)
                return
            }
            cancel.tap()
            let openLink = host.navigationBars["My Apps"].buttons["open-guest-link"]
            let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: openLink)
            XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed, host.debugDescription)
            XCTAssertFalse(host.staticTexts["received-fixture-url"].exists)
            return
        }
        expectReceipt(link, in: host)
    }

    @MainActor
    func testBrowserConfirmsGuestLinkBeforeOpeningIt() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_WEB_URL"] != nil)
        let host = try openManager(environment)
        let pageURL = try XCTUnwrap(environment["LCM_OPEN_LINK_WEB_URL"])
        let link = try XCTUnwrap(environment["LCM_OPEN_LINK_GUEST_URL"])
        submit(pageURL, in: host)
        let linkButton = host.links["Open test Guest"]
        guard linkButton.waitForExistence(timeout: 10) else {
            XCTFail(host.debugDescription)
            return
        }
        linkButton.tap()
        let confirmation = host.alerts["Run App"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), host.debugDescription)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(linkButton.exists, host.debugDescription)
        linkButton.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
        confirmation.buttons["Run"].tap()
        expectReceipt(link, in: host)
    }

    @MainActor
    func testAssociatedWebsiteContinuesInGuest() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_ASSOCIATED_URL"] != nil)
        let host = try openManager(environment)
        let url = try XCTUnwrap(environment["LCM_OPEN_LINK_ASSOCIATED_URL"])
        let guestName = try XCTUnwrap(environment["LCM_OPEN_LINK_ASSOCIATED_APP"])
        submit(url, in: host)
        let confirmation = host.alerts["Run App"]
        guard confirmation.waitForExistence(timeout: 25) else {
            XCTFail(host.debugDescription)
            return
        }
        XCTAssertTrue(confirmation.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", guestName)).firstMatch.exists)
        confirmation.buttons["Run"].tap()
        expectReceipt(url, in: host)
    }

    @MainActor
    private func openManager(_ environment: [String: String]) throws -> XCUIApplication {
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_OPEN_LINK_HOST"]))
        if environment["LCM_OPEN_LINK_USE_STAGED_SELECTION"] != "1" {
            let guest = try XCTUnwrap(environment["LCM_OPEN_LINK_MANAGER"])
            host.launchArguments = ["-selected", guest]
        }
        host.launch()
        return host
    }

    @MainActor
    private func submit(_ url: String, in host: XCUIApplication) {
        let open = host.navigationBars["My Apps"].buttons["open-guest-link"]
        XCTAssertTrue(open.waitForExistence(timeout: 10), host.debugDescription)
        open.tap()
        let alert = host.alerts["Enter URL or URL Scheme"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), host.debugDescription)
        let field = alert.textFields.firstMatch
        field.tap()
        field.typeText(url)
        alert.buttons["OK"].tap()
    }

    @MainActor
    private func expectReceipt(_ url: String, in host: XCUIApplication) {
        let receipt = host.staticTexts["received-fixture-url"]
        let matchesURL = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", url), object: receipt)
        XCTAssertEqual(XCTWaiter.wait(for: [matchesURL], timeout: 18), .completed, host.debugDescription)
    }
}
