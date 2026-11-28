import XCTest

final class MultitaskGuestSmokeTests: XCTestCase {
    @MainActor
    func testClassicLaunchPreservesMultitaskAndUsesPreferredSecondary() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_CLASSIC_HANDOFF_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_HOST"]))
        let secondary = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_SECONDARY"]))
        let activeName = try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_ACTIVE"])
        let privateName = try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_PRIVATE"])
        let sharedName = try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_SHARED"])
        let receipt = try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_RECEIPT"])
        host.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_CLASSIC_HANDOFF_MANAGER"])]
        host.launch()

        let runActive = host.buttons["Run \(activeName)"]
        let minimize = host.images["Rectangle Stack With A Minus Badge"].firstMatch
        XCTAssertTrue(runActive.waitForExistence(timeout: 10), host.debugDescription)
        runActive.tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 10), host.debugDescription)
        minimize.tap()

        let runPrivate = host.buttons["Run \(privateName)"]
        reveal(runPrivate, in: host)
        runPrivate.tap()
        let confirm = host.alerts["Run App"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 8), host.debugDescription)
        XCTAssertTrue(confirm.staticTexts[
            "Some apps are running in multitask mode. Running this app will terminate those apps. Continue?"
        ].exists)
        confirm.buttons["Cancel"].tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
        let runShared = host.buttons["Run \(sharedName)"]
        reveal(runShared, in: host)
        runShared.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(secondary.wait(for: .runningForeground, timeout: 12), host.debugDescription)
        let receiptLabel = secondary.staticTexts[receipt]
        XCTAssertTrue(receiptLabel.waitForExistence(timeout: 12), secondary.debugDescription)
        host.activate()
        reveal(runActive, in: host)
        runActive.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(minimize.waitForExistence(timeout: 8), host.debugDescription)
        minimize.tap()

        reveal(runShared, in: host)
        runShared.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        XCTAssertTrue(secondary.wait(for: .runningForeground, timeout: 12), host.debugDescription)
        XCTAssertTrue(receiptLabel.waitForExistence(timeout: 8), secondary.debugDescription)

        if environment["LCM_CLASSIC_HANDOFF_CONTINUE"] == "1" {
            host.activate()
            reveal(runPrivate, in: host)
            runPrivate.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 8), host.debugDescription)
            confirm.buttons["Continue"].tap()
            let switchConfirmation = host.alerts["LiveContainer"]
            if switchConfirmation.waitForExistence(timeout: 3) {
                switchConfirmation.buttons["OK"].tap()
            }
            XCTAssertTrue(host.staticTexts[receipt].waitForExistence(timeout: 12), host.debugDescription)
            XCTAssertFalse(minimize.exists)
        }
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in host: XCUIApplication) {
        for _ in 0..<4 where !element.isHittable { host.swipeUp() }
        XCTAssertTrue(element.isHittable, host.debugDescription)
    }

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
