import XCTest

final class HostBridgeSmokeTests: XCTestCase {
    @MainActor
    func testRuntimeCatalogAppearsInApps() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_BRIDGE_DYLIB"] != nil)
        let library = try XCTUnwrap(environment["LCM_BRIDGE_DYLIB"])
        let fixture = try XCTUnwrap(environment["LCM_BRIDGE_FIXTURE"])

        let app = XCUIApplication()
        app.launchEnvironment["DYLD_INSERT_LIBRARIES"] = library
        app.launchEnvironment["LCM_BRIDGE_FIXTURE"] = fixture
        app.launch()
        XCTAssertTrue(app.staticTexts["Connected to LiveContainer"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Private · 2"].exists)
        XCTAssertTrue(app.staticTexts["Shared · 2"].exists)
        XCTAssertFalse(app.staticTexts["Hidden"].exists)
        XCTAssertFalse(app.staticTexts["Locked"].exists)
        app.buttons["host-diagnostics"].tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Read only"))
            .firstMatch.waitForExistence(timeout: 5))
        app.buttons["Done"].tap()
        app.buttons["run-Shared-Reader.app"].tap()
        XCTAssertTrue(app.alerts["Couldn’t Open App"].waitForExistence(timeout: 5))
        app.alerts.buttons["OK"].tap()
        let run = app.buttons["run-Private-Launch & Read.app"]
        XCTAssertTrue(run.exists)
        run.tap()
        XCTAssertTrue(app.navigationBars["My Apps"].exists)
        XCTAssertFalse(app.alerts.firstMatch.exists)
    }
}
