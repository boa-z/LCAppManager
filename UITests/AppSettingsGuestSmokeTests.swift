import XCTest

final class AppSettingsGuestSmokeTests: XCTestCase {
    @MainActor
    func testLockAndHideLiveInAppSettings() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_APP_SETTINGS_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_APP_SETTINGS_HOST"]))
        let fixture = try XCTUnwrap(environment["LCM_APP_SETTINGS_FIXTURE"])
        host.activate()
        let card = host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), host.debugDescription)
        card.press(forDuration: 1)
        XCTAssertFalse(host.buttons["Lock App"].exists)
        XCTAssertFalse(host.buttons["Hide App"].exists)
        host.buttons["Settings"].firstMatch.tap()

        let settings = host.navigationBars[fixture]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertTrue(host.staticTexts["Bundle Folder"].exists)
        XCTAssertFalse(host.buttons["Launch Settings"].exists)
        XCTAssertFalse(host.switches["app-hide"].exists)
        let jit = host.switches["Launch with JIT"]
        reveal(jit, in: host)
        let initialJITState = try XCTUnwrap(jit.value as? String)
        tapSwitch(jit)
        XCTAssertNotEqual(jit.value as? String, initialJITState)
        tapSwitch(jit)
        XCTAssertEqual(jit.value as? String, initialJITState)

        let lock = host.switches["app-lock"]
        reveal(lock, in: host)
        XCTAssertEqual(lock.value as? String, "0")
        tapSwitch(lock)
        let hide = host.switches["app-hide"]
        reveal(hide, in: host)
        XCTAssertEqual(lock.value as? String, "1")
        XCTAssertTrue(settings.exists)
        tapSwitch(hide)
        XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 8))
        XCTAssertTrue(card.waitForNonExistence(timeout: 8))

        let hidden = host.buttons["Unlock Hidden Apps"].firstMatch
        reveal(hidden, in: host)
        XCTAssertFalse(host.staticTexts.matching(NSPredicate(format: "label == %@", fixture)).firstMatch.exists)
    }

    @MainActor
    private func reveal(_ element: XCUIElement, in host: XCUIApplication) {
        for _ in 0..<5 where !element.isHittable { host.swipeUp() }
        XCTAssertTrue(element.isHittable, host.debugDescription)
    }

    @MainActor
    private func tapSwitch(_ element: XCUIElement) {
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
    }
}
