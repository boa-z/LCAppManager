import XCTest

final class ClassicGuestSmokeTests: XCTestCase {
    @MainActor
    func testRunAndReturnUseNativeClassicSwitch() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_CLASSIC_RETURN_FIXTURE"] != nil)
        continueAfterFailure = false
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CLASSIC_RETURN_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_CLASSIC_RETURN_FIXTURE"])
        host.launch()

        let toolbar = host.navigationBars["My Apps"]
        let isSecondary = environment["LCM_CLASSIC_RETURN_SECONDARY"] == "1"
        let managerControl = toolbar.buttons[isSecondary ? "apps-help" : "open-guest-link"]
        XCTAssertTrue(managerControl.waitForExistence(timeout: 12), host.debugDescription)
        if isSecondary {
            XCTAssertTrue(host.staticTexts["Manage apps in the primary LiveContainer"].exists)
        }
        let run = host.buttons["Run \(fixture)"]
        if !run.isHittable {
            let search = host.searchFields.firstMatch
            search.tap()
            search.typeText("\(fixture)\n")
        }
        XCTAssertTrue(run.waitForExistence(timeout: 8), host.debugDescription)
        if environment["LCM_CLASSIC_RETURN_LOCKED_ALTERNATE"] == "1" {
            let name = host.staticTexts[fixture].firstMatch
            XCTAssertTrue(name.isHittable, host.debugDescription)
            name.press(forDuration: 1)
            let alternate = host.buttons["Run"].firstMatch
            XCTAssertTrue(alternate.waitForExistence(timeout: 5), host.debugDescription)
            alternate.tap()
            if environment["LCM_CLASSIC_RETURN_CANCEL_AUTH"] == "1" {
                let authentication = XCUIApplication(bundleIdentifier: "com.apple.LocalAuthenticationUIService")
                let cancel = authentication.buttons["Cancel"].firstMatch
                XCTAssertTrue(cancel.waitForExistence(timeout: 8), authentication.debugDescription)
                cancel.tap()
                XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
                let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: run)
                XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 8), .completed)
                XCTAssertTrue(run.identifier.hasPrefix("run-locked-"), host.debugDescription)
                XCTAssertFalse(host.staticTexts["Classic Guest Ready"].exists)
                return
            }
        } else {
            run.tap()
        }
        let guestReady = host.staticTexts["Classic Guest Ready"]
        XCTAssertTrue(guestReady.waitForExistence(timeout: 15), host.debugDescription)
        XCTAssertFalse(managerControl.exists)

        let returnButton = host.buttons["Return to LCAppManager"]
        returnButton.tap()
        let confirmation = host.alerts["LiveContainer"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8), host.debugDescription)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(guestReady.exists)
        XCTAssertFalse(managerControl.exists)

        returnButton.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8), host.debugDescription)
        confirmation.buttons["OK"].tap()
        XCTAssertTrue(managerControl.waitForExistence(timeout: 15), host.debugDescription)
        XCTAssertFalse(guestReady.exists)
    }
}
