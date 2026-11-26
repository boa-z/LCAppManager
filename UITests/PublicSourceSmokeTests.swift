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
        let source = app.staticTexts["AltStore"]
        guard !source.exists else {
            throw XCTSkip("Use a disposable Simulator without an AltStore subscription.")
        }

        app.buttons["Add Source"].tap()
        let field = app.textFields["source-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("https://apps.altstore.io")
        app.buttons["Add"].tap()
        XCTAssertTrue(source.waitForExistence(timeout: 30))

        app.terminate()
        app.launch()
        sourcesTab.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("com.rileytestut.Delta")
        let delta = app.staticTexts["Delta"].firstMatch
        XCTAssertTrue(delta.waitForExistence(timeout: 10))
        delta.tap()
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "com.rileytestut.Delta"))
            .firstMatch.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        sourcesTab.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.press(forDuration: 1)
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        XCTAssertTrue(app.staticTexts["Add an AltStore-compatible source to browse its apps."]
            .waitForExistence(timeout: 5))
    }
}
