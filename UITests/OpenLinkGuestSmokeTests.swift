import XCTest

final class OpenLinkGuestSmokeTests: XCTestCase {
    @MainActor
    func testManuallyOpensGuestLink() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_OPEN_LINK_GUEST_URL"] != nil)
        let host = try openManager(environment)
        let link = try XCTUnwrap(environment["LCM_OPEN_LINK_GUEST_URL"])
        submit(link, in: host)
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
        let guest = try XCTUnwrap(environment["LCM_OPEN_LINK_MANAGER"])
        host.launchArguments = ["-selected", guest]
        host.launch()
        return host
    }

    @MainActor
    private func submit(_ url: String, in host: XCUIApplication) {
        let menu = host.buttons["Sort by"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), host.debugDescription)
        menu.tap()
        host.buttons["open-guest-link"].tap()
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
