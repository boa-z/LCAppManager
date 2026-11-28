import XCTest

final class JITGuestSmokeTests: XCTestCase {
    @MainActor
    func testStoreCertificateReturnsToGuestSettings() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_STORE_CERTIFICATE_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_STORE_CERTIFICATE_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_STORE_CERTIFICATE_GUEST"])
        let store = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_STORE_CERTIFICATE_STORE"]))
        host.launchArguments = ["-selected", guest, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let settings = host.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let importFromStore = host.buttons["host-store-certificate"]
        XCTAssertTrue(importFromStore.waitForExistence(timeout: 5))
        XCTAssertTrue(importFromStore.label.hasPrefix("Import Certificate From"))
        importFromStore.tap()

        if environment["LCM_STORE_CERTIFICATE_BUILT_IN_MISSING"] == "1" {
            let confirmation = host.alerts["Import Certificate From Built-in SideStore"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["OK"].tap()
            let error = host.alerts["Error"]
            XCTAssertTrue(error.staticTexts["Certificate not found. Did you log into built-in SideStore?"]
                .waitForExistence(timeout: 5))
            error.buttons["OK"].tap()
            importFromStore.tap()
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Cancel"].tap()
        }
        XCTAssertTrue(store.buttons["Return Invalid Certificate"].waitForExistence(timeout: 10))
        store.buttons["Return Invalid Certificate"].tap()
        acceptStoreCallbackPrompt()
        let error = host.alerts["Error"]
        XCTAssertTrue(error.staticTexts["LiveContainer couldn’t validate the store’s signing certificate."]
            .waitForExistence(timeout: 10))
        error.buttons["OK"].tap()
        XCTAssertTrue(importFromStore.label.hasPrefix("Import Certificate From"))
        importFromStore.tap()
        if environment["LCM_STORE_CERTIFICATE_BUILT_IN_MISSING"] == "1" {
            let confirmation = host.alerts["Import Certificate From Built-in SideStore"]
            XCTAssertTrue(confirmation.waitForExistence(timeout: 5))
            confirmation.buttons["Cancel"].tap()
        }
        let returnCertificate = store.buttons["Return Test Certificate"]
        XCTAssertTrue(returnCertificate.waitForExistence(timeout: 10))
        returnCertificate.tap()
        acceptStoreCallbackPrompt()
        let refreshed = NSPredicate(format: "label BEGINSWITH %@", "Refresh Certificate from")
        expectation(for: refreshed, evaluatedWith: importFromStore)
        waitForExpectations(timeout: 12)
        XCTAssertTrue(host.buttons["Remove Certificate"].exists)
    }

    @MainActor
    private func acceptStoreCallbackPrompt() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let open = springboard.alerts.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 2) { open.tap() }
    }

    @MainActor
    func testClassicJITWaitsForDebugger() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_CLASSIC_JIT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CLASSIC_JIT_HOST"]))
        let appName = try XCTUnwrap(environment["LCM_CLASSIC_JIT_APP"])
        let debugger = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_CLASSIC_JIT_DEBUGGER"]))
        host.launch()
        let run = host.buttons["Run \(appName)"]
        XCTAssertTrue(run.waitForExistence(timeout: 10), host.debugDescription)
        run.tap()
        XCTAssertTrue(debugger.wait(for: .runningForeground, timeout: 10), host.debugDescription)
        host.activate()

        let waiting = host.navigationBars["Waiting for JIT"]
        XCTAssertTrue(waiting.waitForExistence(timeout: 8), host.debugDescription)
        let dispatchLog = host.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "JIT acquisition will continue in"))
        XCTAssertTrue(dispatchLog.firstMatch.exists, host.debugDescription)
        let runWithoutJIT = host.buttons["Run without JIT"]
        XCTAssertTrue(runWithoutJIT.isEnabled)
        if environment["LCM_CLASSIC_JIT_RUN_WITHOUT"] == "1" {
            runWithoutJIT.tap()
        } else {
            host.buttons["Cancel"].firstMatch.tap()
            XCTAssertTrue(waiting.waitForNonExistence(timeout: 5))
        }
    }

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
