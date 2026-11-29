import XCTest

final class AppsUITests: XCTestCase {
    @MainActor
    func testCustomAppSortCanBeResetAndSaved() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Demo mode · Sample data"].waitForExistence(timeout: 10))

        let sort = app.navigationBars["My Apps"].buttons["Sort by"]
        sort.tap()
        let manage = app.buttons["Rearrange"]
        if manage.exists {
            manage.tap()
        } else {
            let custom = app.buttons["Custom"].firstMatch
            if !custom.exists {
                app.buttons.matching(identifier: "Sort by").allElementsBoundByIndex.last?.tap()
            }
            XCTAssertTrue(custom.waitForExistence(timeout: 5))
            custom.tap()
        }

        let editor = app.navigationBars["Custom"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2.4 - example.atlas"].exists)
        XCTAssertTrue(app.staticTexts["2.3 - example.atlas"].exists)
        app.buttons["Reset"].tap()
        editor.buttons["Done"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(sort.waitForExistence(timeout: 10))
        sort.tap()
        XCTAssertTrue(manage.waitForExistence(timeout: 5))
    }

    @MainActor
    func testCustomSortFollowsNativeLauncher() throws {
        continueAfterFailure = false
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_SORT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_SORT_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_SORT_GUEST"])
        let first = try XCTUnwrap(environment["LCM_SORT_FIRST"])
        let second = try XCTUnwrap(environment["LCM_SORT_SECOND"])
        let editor = host.navigationBars["Custom"]

        func launch(_ selection: String) {
            host.launchArguments = ["-selected", selection, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            host.launch()
            XCTAssertTrue(host.navigationBars["My Apps"].waitForExistence(timeout: 10), host.debugDescription)
        }

        func assertOrder(_ upper: String, _ lower: String) {
            func row(_ name: String) -> XCUIElement {
                host.descendants(matching: .any).matching(NSPredicate(
                    format: "label == %@ OR label BEGINSWITH %@", name, "\(name), "
                )).firstMatch
            }
            let upperRow = row(upper)
            let lowerRow = row(lower)
            XCTAssertTrue(upperRow.waitForExistence(timeout: 5), host.debugDescription)
            XCTAssertTrue(lowerRow.exists, host.debugDescription)
            XCTAssertLessThan(upperRow.frame.minY, lowerRow.frame.minY)
        }

        launch(guest)
        assertOrder(second, first)
        host.navigationBars["My Apps"].buttons["Sort by"].tap()
        let rearrange = host.buttons["Rearrange"]
        XCTAssertTrue(rearrange.waitForExistence(timeout: 5), host.debugDescription)
        rearrange.tap()
        XCTAssertTrue(editor.waitForExistence(timeout: 5), host.debugDescription)
        assertOrder(second, first)
        let reset = host.buttons["Reset"]
        for _ in 0..<6 where !reset.isHittable { host.swipeUp() }
        reset.tap()
        editor.buttons["Done"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        assertOrder(first, second)

        host.terminate()
        launch("ui")
        assertOrder(first, second)
    }

    @MainActor
    func testBulkSourceReviewRequiresConfirmation() {
        let app = XCUIApplication()
        app.launch()
        let sourcesTab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch
        sourcesTab.tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
        let host = "test-\(UUID().uuidString.prefix(8).lowercased()).invalid"
        let url = "https://\(host)/feed"

        func review(_ input: String) {
            app.buttons["Add Source"].tap()
            app.buttons["Transfer Sources"].tap()
            app.buttons["Import Sources"].tap()
            let editor = app.textViews["bulk-source-urls"]
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            editor.tap()
            editor.typeText(input)
            app.buttons["Review"].tap()
            XCTAssertTrue(app.staticTexts[url].waitForExistence(timeout: 5))
        }

        review("\(url)\nhttp://\(host)/")
        XCTAssertTrue(app.staticTexts["Invalid URLs: 1"].exists)
        app.buttons["Edit"].tap()
        app.buttons["Cancel"].tap()
        app.navigationBars["Add Source"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["source-\(url)"].exists)

        review("\(url)\n\(url)")
        XCTAssertTrue(app.staticTexts["Duplicate URLs: 1"].exists)
        app.buttons["Add Sources"].tap()
        XCTAssertTrue(app.staticTexts[url].waitForExistence(timeout: 5))
        app.navigationBars["Add Source"].buttons["Close"].tap()
        XCTAssertTrue(app.buttons["source-\(url)"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        sourcesTab.tap()
        let subscription = app.buttons["source-\(url)"]
        XCTAssertTrue(subscription.waitForExistence(timeout: 5))
        subscription.press(forDuration: 1)
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        let confirm = app.buttons["Remove"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(subscription.waitForNonExistence(timeout: 5))
    }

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
        app.buttons["submit-source"].tap()
        XCTAssertTrue(app.staticTexts["source-add-error"].waitForExistence(timeout: 5))
        app.navigationBars["Add Source"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testDemoSearchDetailRefreshAndHostStatus() {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Demo mode · Sample data"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Field Notes"].exists)
        XCTAssertTrue(app.staticTexts["Data folder not created yet"].firstMatch.exists)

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
        app.staticTexts.matching(identifier: "app-Private-Atlas.app").firstMatch.tap()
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
