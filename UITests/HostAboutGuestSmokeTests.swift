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
    }
}
