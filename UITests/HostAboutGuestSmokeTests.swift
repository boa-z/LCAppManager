import XCTest

final class HostAboutGuestSmokeTests: XCTestCase {
    @MainActor
    func testAboutShowsRunningHostVersion() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_ABOUT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_ABOUT_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_ABOUT_GUEST"])
        let version = try XCTUnwrap(environment["LCM_ABOUT_VERSION"])
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let settings = host.descendants(matching: .any).matching(identifier: "Settings").firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 10), host.debugDescription)
        settings.tap()
        XCTAssertTrue(host.navigationBars["Settings"].waitForExistence(timeout: 5), host.debugDescription)

        let versionRow = host.staticTexts["host-version"]
        for _ in 0..<7 where !versionRow.isHittable { host.swipeUp() }
        XCTAssertTrue(versionRow.exists, host.debugDescription)
        XCTAssertEqual(versionRow.label, "Version \(version)")
        for name in ["LiveContainer/LiveContainer", "khanhduytran0", "Huge_Black"] {
            let link = host.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch
            XCTAssertTrue(link.exists, host.debugDescription)
        }

        if environment["LCM_ABOUT_DEVELOPER_SETTINGS"] == "1" {
            continueAfterFailure = false
            let setting = host.switches["host-developer-keepSelectedWhenQuit"]
            XCTAssertFalse(setting.exists)
            host.swipeUp()
            versionRow.tap(withNumberOfTaps: 4, numberOfTouches: 1)
            let revealedTooEarly = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true"), object: setting)
            revealedTooEarly.isInverted = true
            wait(for: [revealedTooEarly], timeout: 1)
            versionRow.tap(withNumberOfTaps: 5, numberOfTouches: 1)
            for _ in 0..<5 where !setting.isHittable { host.swipeUp() }
            XCTAssertTrue(setting.exists, host.debugDescription)
            let startingValue = try XCTUnwrap(setting.value as? String)
            let toggle = setting.switches.firstMatch
            if toggle.isHittable { toggle.tap() }
            else { setting.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap() }
            XCTAssertNotEqual(setting.value as? String, startingValue)
            if toggle.isHittable { toggle.tap() }
            else { setting.coordinate(withNormalizedOffset: CGVector(dx: 0.86, dy: 0.5)).tap() }
            XCTAssertEqual(setting.value as? String, startingValue)
            let reset = host.buttons["Reset Symbol Offsets"]
            for _ in 0..<4 where !reset.isHittable { host.swipeUp() }
            XCTAssertTrue(reset.exists, host.debugDescription)
            reset.tap()
            XCTAssertFalse(host.alerts["Couldn’t Update Setting"].exists)
        }
    }
}
