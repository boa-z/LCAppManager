import XCTest

final class AppsUITests: XCTestCase {
    @MainActor
    func testSourcesRejectInsecureURL() {
        let app = XCUIApplication()
        app.launch()
        app.descendants(matching: .any).matching(identifier: "Sources").firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
        app.buttons["Add Source"].tap()
        let field = app.textFields["source-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("http://example.com/source.json")
        app.buttons["Add"].tap()
        XCTAssertTrue(app.staticTexts["source-add-error"].waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDemoSearchDetailRefreshAndHostStatus() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Demo mode · Sample data"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Field Notes"].exists)

        app.buttons["refresh"].tap()
        app.buttons["host-diagnostics"].tap()
        XCTAssertTrue(app.navigationBars["Host diagnostics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Demo only")).firstMatch.exists)
        app.buttons["Done"].tap()

        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("example.atlas")
        XCTAssertTrue(app.staticTexts["Atlas Reader"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Field Notes"].exists)
        app.staticTexts["Private · 2.4"].tap()
        XCTAssertTrue(app.navigationBars["Atlas Reader"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Atlas.app")).firstMatch.exists)
    }

    @MainActor
    func testDefaultModeIsDisconnected() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["Disconnected"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["No compatible host is connected."].exists)
        XCTAssertFalse(app.staticTexts["Atlas Reader"].exists)
        app.buttons["host-diagnostics"].tap()
        XCTAssertTrue(app.navigationBars["Host diagnostics"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "LC_HOME_PATH")).firstMatch.exists)
    }

    @MainActor
    func testEnvironmentHintAloneDoesNotEnableListing() {
        let app = XCUIApplication()
        app.launchEnvironment["LC_HOME_PATH"] = "/"
        app.launch()
        XCTAssertTrue(app.staticTexts["LiveContainer runtime hints detected"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["The host cannot supply a filtered app list."].exists)
        XCTAssertFalse(app.staticTexts["Atlas Reader"].exists)
    }

    @MainActor
    func testExplicitDemoToggleRestoresHostMode() {
        let app = XCUIApplication()
        app.launchEnvironment["LC_HOME_PATH"] = "/"
        app.launch()
        XCTAssertTrue(app.staticTexts["LiveContainer runtime hints detected"].waitForExistence(timeout: 10))
        app.buttons["host-diagnostics"].tap()
        app.buttons["switch-demo-mode"].tap()
        XCTAssertTrue(app.staticTexts["Demo mode · Sample data"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Atlas Reader"].firstMatch.exists)

        app.buttons["host-diagnostics"].tap()
        app.buttons["switch-demo-mode"].tap()
        XCTAssertTrue(app.staticTexts["LiveContainer runtime hints detected"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Atlas Reader"].exists)
    }
}
