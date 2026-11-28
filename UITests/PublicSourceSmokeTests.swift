import XCTest

final class PublicSourceSmokeTests: XCTestCase {
    @MainActor
    func testAddBrowseAndRemovePublicSource() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LCM_PUBLIC_SOURCE_SMOKE"] == "1")
        let app = XCUIApplication()
        app.launch()
        let sourcesTab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch
        sourcesTab.tap()
        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5))
        let url = "https://apps.altstore.io/"
        let otherURL = "https://cdn.altstore.io/file/altstore/apps.json"
        let source = app.buttons["source-\(url)"]
        let otherSource = app.buttons["source-\(otherURL)"]
        guard !source.exists, !otherSource.exists else {
            throw XCTSkip("Use a disposable Simulator without an AltStore subscription.")
        }

        addSource(url, to: app)
        XCTAssertTrue(source.waitForExistence(timeout: 30))
        addSource(otherURL, to: app)
        XCTAssertTrue(otherSource.waitForExistence(timeout: 30))

        app.terminate()
        app.launch()
        sourcesTab.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "Collapsed")
        source.tap()
        XCTAssertEqual(source.value as? String, "Expanded")
        XCTAssertTrue(app.navigationBars["Sources"].exists)
        source.tap()
        XCTAssertEqual(source.value as? String, "Collapsed")
        app.buttons["Refresh All Sources"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("com.rileytestut.Delta")
        let matches = app.staticTexts.matching(identifier: "Delta")
        let bothSources = NSPredicate { _, _ in matches.count == 2 }
        expectation(for: bothSources, evaluatedWith: nil)
        waitForExpectations(timeout: 30)
        matches.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Delta"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "com.rileytestut.Delta"))
            .firstMatch.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        sourcesTab.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        removeSource(source, from: app)
        removeSource(otherSource, from: app)
        XCTAssertTrue(app.staticTexts["Add an AltStore-compatible source to browse its apps."]
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testInlineSourceOpensHostInstall() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_PUBLIC_SOURCE_HOST"] != nil)
        let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_HOST"]))
        app.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_GUEST"]),
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch
        tab.tap()
        let url = "https://apps.altstore.io/"
        let source = app.buttons["source-\(url)"]
        if !source.exists { addSource(url, to: app) }
        XCTAssertTrue(source.waitForExistence(timeout: 30))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("com.rileytestut.Delta")
        let install = app.buttons["Install Delta"].firstMatch
        XCTAssertTrue(install.waitForExistence(timeout: 20))
        install.tap()
        XCTAssertTrue(app.navigationBars["Install from URL"].waitForExistence(timeout: 10))
        let input = app.textFields["ipa-url"]
        let installURL = try XCTUnwrap(URL(string: try XCTUnwrap(input.value as? String)))
        XCTAssertEqual(installURL.scheme, "https")
        XCTAssertTrue(app.buttons["Download"].isEnabled)
        app.buttons["Done"].tap()
    }

    @MainActor
    private func addSource(_ url: String, to app: XCUIApplication) {
        app.buttons["Add Source"].tap()
        let field = app.textFields["source-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(url)
        app.buttons["Add"].tap()
    }

    @MainActor
    private func removeSource(_ source: XCUIElement, from app: XCUIApplication) {
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.press(forDuration: 1)
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
    }
}
