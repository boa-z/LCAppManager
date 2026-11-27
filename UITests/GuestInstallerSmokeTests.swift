import XCTest

final class GuestInstallerSmokeTests: XCTestCase {
    @MainActor
    func testReplaceVisiblePrivateCopyInRunningGuest() throws {
        let environment = ProcessInfo.processInfo.environment
        try XCTSkipUnless(environment["LCM_REPLACEMENT_HOST"] != nil)
        let host = XCUIApplication(bundleIdentifier: try XCTUnwrap(environment["LCM_REPLACEMENT_HOST"]))
        let archive = try XCTUnwrap(environment["LCM_REPLACEMENT_ARCHIVE"])
        let directory = try XCTUnwrap(environment["LCM_REPLACEMENT_DIRECTORY"])
        let version = try XCTUnwrap(environment["LCM_REPLACEMENT_VERSION"])
        host.activate()

        let status = host.staticTexts["connection-message"]
        XCTAssertTrue(status.waitForExistence(timeout: 10))
        XCTAssertEqual(status.label, "Connected to LiveContainer")
        let app = host.buttons.containing(NSPredicate(format: "identifier CONTAINS %@", "app-Private-\(directory)")).firstMatch
        XCTAssertTrue(app.exists)
        XCTAssertFalse(app.label.contains("Private · \(version)"))
        let count = host.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Apps: ")).firstMatch.label

        host.navigationBars["My Apps"].buttons["Add"].tap()
        host.buttons["Install IPA File"].tap()
        let file = host.cells.containing(NSPredicate(format: "label BEGINSWITH %@", archive)).firstMatch
        if !file.waitForExistence(timeout: 4) {
            let browse = host.buttons["Browse"].firstMatch
            if browse.waitForExistence(timeout: 3) { browse.tap() }
            let search = host.navigationBars["FullDocumentManagerViewControllerNavigationBar"].searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.tap()
            search.typeText("\(archive)\n")
        }
        XCTAssertTrue(file.waitForExistence(timeout: 10))
        file.tap()
        let confirmation = host.alerts["Install IPA?"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 10))
        confirmation.buttons["Install"].tap()

        let choices = host.alerts["Installation"]
        XCTAssertTrue(choices.buttons["Install as New App"].waitForExistence(timeout: 10))
        choices.buttons[directory].tap()
        let expectedVersion = NSPredicate(format: "label CONTAINS %@", "Private · \(version)")
        let updated = XCTNSPredicateExpectation(predicate: expectedVersion, object: app)
        XCTAssertEqual(XCTWaiter.wait(for: [updated], timeout: 15), .completed)
        XCTAssertTrue(host.staticTexts[count].exists)
    }
}
