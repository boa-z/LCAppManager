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
        app.buttons["Refresh All"].tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 30))
        search.tap()
        search.typeText("com.rileytestut.Delta\n")
        let bundleID = "com.rileytestut.Delta"
        let firstApp = app.buttons["source-app-\(url)-\(bundleID)"]
        let otherApp = app.buttons["source-app-\(otherURL)-\(bundleID)"]
        XCTAssertTrue(firstApp.waitForExistence(timeout: 30), app.debugDescription)
        for _ in 0..<3 where !otherApp.isHittable { app.swipeUp() }
        XCTAssertTrue(otherApp.waitForExistence(timeout: 20), app.debugDescription)
        otherApp.tap()
        XCTAssertTrue(app.navigationBars["Delta"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "com.rileytestut.Delta"))
            .firstMatch.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        sourcesTab.tap()
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        app.buttons["Add Source"].tap()
        let managed = app.staticTexts[url]
        XCTAssertTrue(managed.waitForExistence(timeout: 5))
        managed.swipeLeft()
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        confirmRemoval(in: app)
        XCTAssertTrue(managed.waitForNonExistence(timeout: 5))
        app.navigationBars["Add Source"].buttons["Close"].tap()
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
        removeSource(otherSource, from: app)
        XCTAssertTrue(app.staticTexts["Add a source to start browsing apps."]
            .waitForExistence(timeout: 5))
    }

    @MainActor
    func testSourceLinkSelectsSourcesInsideHost() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["LCM_PUBLIC_SOURCE_HOST"] != nil)
        guard #available(iOS 16.4, *) else { throw XCTSkip("Opening URLs requires iOS 16.4.") }
        let environment = ProcessInfo.processInfo.environment
        let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_HOST"]))
        app.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_GUEST"]),
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        XCTAssertTrue(app.navigationBars["My Apps"].waitForExistence(timeout: 10))
        let sourceAddress = "test-\(UUID().uuidString.prefix(8).lowercased()).invalid/catalog"
        let sourceURL = "https://\(sourceAddress)"
        var link = try XCTUnwrap(URLComponents(string: "livecontainer://source"))
        link.queryItems = [URLQueryItem(name: "url", value: sourceAddress)]
        app.open(try XCTUnwrap(link.url))

        XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 10), app.debugDescription)
        let source = app.buttons["source-\(sourceURL)"]
        XCTAssertTrue(source.waitForExistence(timeout: 5), app.debugDescription)
        removeSource(source, from: app)
    }

    @MainActor
    func testSourceSubscriptionsFollowNativeLauncher() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_SHARED_SOURCE_SMOKE"] == "1")
        let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_HOST"]))
        let guest = try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_GUEST"])
        let stock = "https://native-subscription.invalid/source.json"
        let migrated = "https://migrated-subscription.invalid/source.json"
        let added = "https://new-subscription.invalid/source.json"
        func openSources(_ selection: String) {
            app.launchArguments = ["-selected", selection, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let tab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch
            XCTAssertTrue(tab.waitForExistence(timeout: 8), app.debugDescription)
            tab.tap()
            XCTAssertTrue(app.navigationBars["Sources"].waitForExistence(timeout: 5), app.debugDescription)
        }

        openSources(guest)
        XCTAssertTrue(app.buttons["source-\(stock)"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["source-\(migrated)"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["source-\(added)"].exists)
        addSource(added, to: app, input: "new-subscription.invalid/source.json")

        app.terminate()
        openSources("ui")
        app.buttons["Add Source"].tap()
        XCTAssertTrue(app.staticTexts[stock].waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(app.staticTexts[added].exists)
        let legacy = app.staticTexts[migrated]
        XCTAssertTrue(legacy.exists)
        legacy.swipeLeft()
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5), app.debugDescription)
        remove.tap()
        confirmRemoval(in: app)
        XCTAssertTrue(legacy.waitForNonExistence(timeout: 5), app.debugDescription)

        app.terminate()
        openSources(guest)
        XCTAssertTrue(app.buttons["source-\(stock)"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["source-\(added)"].exists)
        XCTAssertFalse(app.buttons["source-\(migrated)"].exists)
    }

    @MainActor
    func testInlineSourceOpensHostInstall() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_SOURCE_INSTALL_URL"] != nil)
        let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_HOST"]))
        app.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_GUEST"]),
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let tab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch
        tab.tap()
        let url = try XCTUnwrap(environment["LCM_SOURCE_INSTALL_URL"])
        let directory = try XCTUnwrap(environment["LCM_SOURCE_INSTALL_DIRECTORY"])
        if let cancellationURL = environment["LCM_SOURCE_CANCEL_URL"] {
            let slowSource = app.buttons["source-\(cancellationURL)"]
            if !slowSource.exists { addSource(cancellationURL, to: app) }
            slowSource.tap()
            let install = app.buttons["Install Source Cancel Fixture"]
            XCTAssertTrue(install.waitForExistence(timeout: 10), app.debugDescription)
            install.tap()
            let cancel = app.buttons["Cancel Download"]
            XCTAssertTrue(cancel.waitForExistence(timeout: 10), app.debugDescription)
            cancel.tap()
            XCTAssertTrue(app.navigationBars["My Apps"].waitForExistence(timeout: 8))
            XCTAssertFalse(app.alerts["Installation"].exists)
            XCTAssertFalse(app.alerts["Install IPA?"].exists)
            let original = app.staticTexts.matching(NSPredicate(
                format: "identifier == %@ AND label BEGINSWITH %@", "app-Private-\(directory)", "1.0 - "
            )).firstMatch
            XCTAssertTrue(original.waitForExistence(timeout: 10), app.debugDescription)
            tab.tap()
            removeSource(slowSource, from: app)
        }
        let source = app.buttons["source-\(url)"]
        if !source.exists { addSource(url, to: app) }
        XCTAssertTrue(source.waitForExistence(timeout: 30))
        source.tap()
        let install = app.buttons["Install Source Install Fixture"].firstMatch
        XCTAssertTrue(install.waitForExistence(timeout: 20))
        install.tap()
        let choices = app.alerts["Installation"]
        XCTAssertTrue(choices.buttons["Install as New App"].waitForExistence(timeout: 20), app.debugDescription)
        XCTAssertFalse(app.alerts["Install IPA?"].exists)
        XCTAssertTrue(choices.buttons[directory].exists)
        choices.buttons[directory].tap()
        let version = app.staticTexts.matching(NSPredicate(
            format: "identifier == %@ AND label BEGINSWITH %@", "app-Private-\(directory)", "2.0 - "
        )).firstMatch
        XCTAssertTrue(version.waitForExistence(timeout: 20), app.debugDescription)
    }

    @MainActor
    func testRedirectedSourceKeepsRelativeInstallLinkAfterRelaunch() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_RELATIVE_SOURCE_URL"] != nil)
        let sourceURL = try XCTUnwrap(environment["LCM_RELATIVE_SOURCE_URL"])
        let expectedDownload = try XCTUnwrap(environment["LCM_RELATIVE_SOURCE_DOWNLOAD"])
        let app = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_HOST"]))
        app.launchArguments = ["-selected", try XCTUnwrap(environment["LCM_PUBLIC_SOURCE_GUEST"]),
                               "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let source = app.buttons["source-\(sourceURL)"]
        let tab = app.descendants(matching: .any).matching(identifier: "Sources").firstMatch

        app.launch()
        tab.tap()
        addSource(sourceURL, to: app)
        openFixtureDownload(in: app, source: source, expected: expectedDownload)
        app.terminate()
        app.launch()
        tab.tap()
        XCTAssertTrue(app.staticTexts["Unable to refresh this source."].waitForExistence(timeout: 15),
                      app.debugDescription)
        openFixtureDownload(in: app, source: source, expected: expectedDownload)
        tab.tap()
        removeSource(source, from: app)
    }

    @MainActor
    private func openFixtureDownload(in app: XCUIApplication, source: XCUIElement, expected: String) {
        XCTAssertTrue(source.waitForExistence(timeout: 10), app.debugDescription)
        source.tap()
        let install = app.buttons["Install Relative Fixture"]
        XCTAssertTrue(install.waitForExistence(timeout: 10), app.debugDescription)
        install.tap()
        XCTAssertTrue(app.navigationBars["Install from URL"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["ipa-url"].value as? String, expected)
        XCTAssertTrue(app.staticTexts["The download server returned HTTP 404."].waitForExistence(timeout: 12),
                      app.debugDescription)
        app.buttons["Done"].tap()
    }

    @MainActor
    private func addSource(_ url: String, to app: XCUIApplication, input: String? = nil) {
        app.buttons["Add Source"].tap()
        let field = app.textFields["source-url"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(input ?? url)
        app.buttons["submit-source"].tap()
        XCTAssertTrue(app.staticTexts[url].waitForExistence(timeout: 5))
        app.navigationBars["Add Source"].buttons["Close"].tap()
    }

    @MainActor
    private func removeSource(_ source: XCUIElement, from app: XCUIApplication) {
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        source.press(forDuration: 1)
        let remove = app.buttons["Remove Source"].firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.tap()
        confirmRemoval(in: app)
        XCTAssertTrue(source.waitForNonExistence(timeout: 5))
    }

    @MainActor
    private func confirmRemoval(in app: XCUIApplication) {
        let confirm = app.buttons["Remove"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), app.debugDescription)
        confirm.tap()
    }
}
