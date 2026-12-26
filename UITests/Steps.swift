import XCTest

extension XCTestCase {
    /// Keeps a screenshot in the test results.
    @MainActor
    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

@MainActor
extension XCUIApplication {
    func createVault(_ name: String) {
        let button = buttons["New vault"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 10))
        button.tap()
        answer("New vault", with: name)
    }

    func openVault(_ name: String) {
        let vault = staticTexts[name].firstMatch
        XCTAssertTrue(vault.waitForExistence(timeout: 10))
        vault.tap()
        XCTAssertTrue(navigationBars[name].waitForExistence(timeout: 5))
    }

    func createNote(_ name: String) {
        buttons["New"].firstMatch.tap()
        buttons["New note"].firstMatch.tap()
        answer("New note", with: name)
    }

    private func answer(_ title: String, with text: String) {
        let alert = alerts[title]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.textFields.firstMatch.typeText(text)
        alert.buttons["Create"].tap()
    }
}
