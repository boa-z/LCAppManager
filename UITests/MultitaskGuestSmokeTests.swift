import XCTest

final class MultitaskGuestSmokeTests: XCTestCase {
    @MainActor
    func testRunOpensAndRestoresVirtualWindow() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_MULTITASK_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_MULTITASK_HOST"]))
        let name = try XCTUnwrap(environment["LCM_MULTITASK_APP"])
        host.activate()

        let status = host.staticTexts["connection-message"]
        XCTAssertTrue(status.waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertEqual(status.label, "Connected to LiveContainer")
        let run = host.buttons["Run \(name)"]
        XCTAssertTrue(run.waitForExistence(timeout: 5), host.debugDescription)
        run.tap()

        let minimize = host.images["Rectangle Stack With A Minus Badge"].firstMatch
        XCTAssertTrue(minimize.waitForExistence(timeout: 10), host.debugDescription)
        XCTAssertFalse(host.alerts.firstMatch.exists, host.debugDescription)
        minimize.tap()
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in run.isEnabled && run.isHittable }, object: run)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, host.debugDescription)
        run.tap()
        XCTAssertFalse(host.alerts.firstMatch.exists, host.debugDescription)
        XCTAssertEqual(host.state, .runningForeground)
    }
}
