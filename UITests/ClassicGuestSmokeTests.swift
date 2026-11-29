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

        let run = host.buttons["Run \(fixture)"]
        XCTAssertTrue(run.waitForExistence(timeout: 12), host.debugDescription)
        run.tap()
        let guestReady = host.staticTexts["Classic Guest Ready"]
        XCTAssertTrue(guestReady.waitForExistence(timeout: 15), host.debugDescription)
        XCTAssertFalse(run.exists)

        let returnButton = host.buttons["Return to LCAppManager"]
        returnButton.tap()
        let confirmation = host.alerts["LiveContainer"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8), host.debugDescription)
        confirmation.buttons["Cancel"].tap()
        XCTAssertTrue(guestReady.exists)
        XCTAssertFalse(run.exists)

        returnButton.tap()
        XCTAssertTrue(confirmation.waitForExistence(timeout: 8), host.debugDescription)
        confirmation.buttons["OK"].tap()
        XCTAssertTrue(run.waitForExistence(timeout: 15), host.debugDescription)
        XCTAssertFalse(guestReady.exists)
    }
}
