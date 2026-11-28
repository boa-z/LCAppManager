import XCTest

final class OpenLinkGuestSmokeTests: XCTestCase {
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
