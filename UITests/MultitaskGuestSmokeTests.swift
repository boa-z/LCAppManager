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

    @MainActor
    func testMultitaskWindowDispatchesJITToDebuggerGuest() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_MULTITASK_JIT_RECEIPT"] != nil)
        let bundleID = try XCTUnwrap(environment["LCM_MULTITASK_HOST"])
        let host = XCUIApplication(bundleIdentifier: bundleID)
        let target = try XCTUnwrap(environment["LCM_MULTITASK_APP"])
        let manager = try XCTUnwrap(environment["LCM_MULTITASK_JIT_MANAGER"])
        let receipt = try XCTUnwrap(environment["LCM_MULTITASK_JIT_RECEIPT"])
        let script = try XCTUnwrap(environment["LCM_MULTITASK_JIT_SCRIPT"])
        let usesStos = environment["LCM_MULTITASK_JIT_STOS"] == "1"
        let receiptFolder = URL(fileURLWithPath: receipt).deletingLastPathComponent()
        guard FileManager.default.fileExists(atPath: receiptFolder.path) else {
            XCTFail("Resolve the debugger fixture’s receipt directory again after installing the Simulator Host.")
            return
        }
        guard (try? String(contentsOfFile: receipt, encoding: .utf8))?.isEmpty != false else {
            XCTFail("Clear the old debugger fixture receipt before running this test.")
            return
        }
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let run = host.buttons["Run \(target)"]
        XCTAssertTrue(run.waitForExistence(timeout: 10), host.debugDescription)
        run.tap()
        let received = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (try? String(contentsOfFile: receipt, encoding: .utf8))?.isEmpty == false
        }, object: nil)
        guard XCTWaiter.wait(for: [received], timeout: 20) == .completed else {
            XCTFail("The debugger did not write a receipt. \(host.debugDescription)")
            return
        }
        let rawURL = try String(contentsOfFile: receipt, encoding: .utf8)
        let route = try XCTUnwrap(URLComponents(string: rawURL))
        XCTAssertEqual(route.scheme, usesStos ? "stosdebug" : "stikjit")
        XCTAssertEqual(route.host, usesStos ? "enableJIT" : "enable-jit")
        let query = try XCTUnwrap(route.queryItems)
        XCTAssertEqual(query.first { $0.name == (usesStos ? "bundleId" : "bundle-id") }?.value, bundleID)
        XCTAssertEqual(query.first { $0.name == (usesStos ? "script" : "script-data") }?.value, script)
        if usesStos {
            XCTAssertEqual(query.first { $0.name == "relaunchApp" }?.value, "false")
            XCTAssertEqual(query.first { $0.name == "forcePID" }?.value, "true")
        }
        XCTAssertGreaterThan(Int(query.first { $0.name == "pid" }?.value ?? "") ?? 0, 0)
        XCTAssertEqual(host.state, .runningForeground)
        XCTAssertFalse(host.alerts.firstMatch.exists, host.debugDescription)
    }

    @MainActor
    func testManagerRecoversAfterNativeGuestWindowRelaunch() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_NATIVE_WINDOW_RELAUNCH"] == "1")
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_MULTITASK_HOST"]))
        let target = try XCTUnwrap(environment["LCM_MULTITASK_APP"])
        let manager = try XCTUnwrap(environment["LCM_MULTITASK_JIT_MANAGER"])
        let metadata = try XCTUnwrap(environment["LCM_NATIVE_WINDOW_METADATA"])
        func launchDate() -> Date? {
            guard let data = FileManager.default.contents(atPath: metadata),
                  let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
                return nil
            }
            return values["lastLaunched"] as? Date
        }
        let original = launchDate() ?? .distantPast
        host.launchArguments = ["-selected", manager, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        host.launch()

        let run = host.buttons["Run \(target)"]
        XCTAssertTrue(run.waitForExistence(timeout: 15), host.debugDescription)
        run.tap()
        let launched = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (launchDate() ?? .distantPast) > original
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [launched], timeout: 15), .completed, host.debugDescription)
        host.terminate()
        host.launch()
        XCTAssertTrue(run.waitForExistence(timeout: 15), host.debugDescription)
        XCTAssertTrue(run.isHittable, host.debugDescription)
        XCTAssertFalse(host.staticTexts["This guest window is no longer available."].exists)
    }
}
