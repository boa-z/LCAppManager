import XCTest

final class JITGuestSmokeTests: XCTestCase {
    @MainActor
    func testJITEnablerControlsFieldsAndPersistsHostValues() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_JIT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_JIT_HOST"]))
        if let guest = environment["LCM_JIT_GUEST"] {
            host.launchArguments = ["-selected", guest]
        }
        host.activate()

        openJITSettings(in: host)
        selectEnabler("StikDebug", in: host)
        let address = host.textFields["host-jit-address"]
        let udid = host.textFields["host-jit-udid"]
        XCTAssertFalse(address.exists)
        XCTAssertFalse(udid.exists)

        selectEnabler("JitStreamer-EB (Relaunch)", in: host)
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        XCTAssertFalse(udid.exists)
        replaceText(in: address, with: "http://example.invalid:9172")

        selectEnabler("SideJITServer/JITStreamer 2.0", in: host)
        XCTAssertEqual(address.value as? String, "http://example.invalid:9172")
        XCTAssertTrue(udid.waitForExistence(timeout: 5))
        replaceText(in: udid, with: "LCM-TEST-DEVICE")

        host.terminate()
        host.launch()
        openJITSettings(in: host)
        XCTAssertEqual(address.value as? String, "http://example.invalid:9172")
        XCTAssertEqual(udid.value as? String, "LCM-TEST-DEVICE")
    }

    @MainActor
    private func openJITSettings(in host: XCUIApplication) {
        let settings = host.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let enabler = host.buttons["host-jit-enabler"]
        for _ in 0..<5 where !enabler.isHittable {
            host.swipeUp()
        }
        XCTAssertTrue(enabler.isHittable, host.debugDescription)
    }

    @MainActor
    private func selectEnabler(_ title: String, in host: XCUIApplication) {
        let enabler = host.buttons["host-jit-enabler"]
        XCTAssertTrue(enabler.waitForExistence(timeout: 5))
        enabler.tap()
        let option = host.buttons[title].firstMatch
        XCTAssertTrue(option.waitForExistence(timeout: 5), host.debugDescription)
        option.tap()
    }

    @MainActor
    private func replaceText(in field: XCUIElement, with text: String) {
        field.tap()
        if let current = field.value as? String, current != field.placeholderValue {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        field.typeText(text + "\n")
        XCTAssertEqual(field.value as? String, text)
    }
}
