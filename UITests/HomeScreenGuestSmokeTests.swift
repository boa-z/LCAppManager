import XCTest

final class HomeScreenGuestSmokeTests: XCTestCase {
    @MainActor
    func testExportsAppIconAndPresentsWebClip() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_HOME_SCREEN_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_HOME_SCREEN_HOST"]))
        let appName = try XCTUnwrap(environment["LCM_HOME_SCREEN_APP"])
        host.activate()
        XCTAssertTrue(host.staticTexts["connection-message"].waitForExistence(timeout: 10), host.debugDescription)
        let card = host.staticTexts[appName].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)

        select("Save App Icon", style: "Original", card: card, in: host)
        let save = host.buttons["DOCPicker.actionButton"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 15), host.debugDescription)
        let hostFolder = host.cells["LiveContainer, Container"].firstMatch
        if hostFolder.exists {
            hostFolder.tap()
            XCTAssertTrue(host.navigationBars.staticTexts["LiveContainer"].firstMatch.waitForExistence(timeout: 5))
        }
        let filename = host.textFields["DOCPicker.filenameTextField"].firstMatch
        if filename.isHittable {
            filename.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            filename.typeText("-\(UUID().uuidString.prefix(8))")
        }
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 10), host.debugDescription)

        select("Create App Clip", style: "Light", card: card, in: host)
        let ignore = host.buttons["Ignore"].firstMatch
        XCTAssertTrue(ignore.waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertTrue(host.buttons["Allow"].firstMatch.exists)
        XCTAssertFalse(host.alerts["Couldn’t Prepare Home Screen Item"].exists)
        ignore.tap()
    }

    @MainActor
    private func select(_ name: String, style: String, card: XCUIElement, in host: XCUIApplication) {
        card.press(forDuration: 1)
        let menu = host.buttons["Add to Home Screen"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.tap()
        let action = host.buttons[name]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        action.tap()
        let choose = host.alerts["Please select an icon style"].buttons[style]
        XCTAssertTrue(choose.waitForExistence(timeout: 5))
        choose.tap()
    }
}
