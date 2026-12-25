import XCTest

/// Pairs with a real sync peer. `scripts/pairing-test.sh` starts one and passes its code.
final class PairingUITests: XCTestCase {
    @MainActor
    func testPairDownloadAndEdit() throws {
        guard let code = ProcessInfo.processInfo.environment["DENOTE_PAIRING_CODE"], !code.isEmpty else {
            throw XCTSkip("Run scripts/pairing-test.sh")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-reset-data"]
        app.launch()

        app.staticTexts["Sync"].firstMatch.tap()
        let field = app.textFields["Pairing code"]
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText(code)
        app.buttons["Pair"].tap()

        let download = app.buttons["Download to this device"]
        XCTAssertTrue(download.waitForExistence(timeout: 30))
        download.tap()
        XCTAssertTrue(app.buttons["Stop syncing"].waitForExistence(timeout: 30))
        capture("paired")
        app.navigationBars.buttons.firstMatch.tap()

        app.openVault("Notes")
        app.staticTexts["inbox.md"].tap()
        XCTAssertTrue(app.staticTexts["from the desktop"].waitForExistence(timeout: 10))
        app.buttons["Edit"].tap()
        let editor = app.textViews["editor"]
        editor.tap()
        editor.typeText("from the phone\n")
        // Leaving the app right after typing must still save and send the note.
        XCUIDevice.shared.press(.home)
        // The script now checks that the text reached the other device.
        sleep(5)
    }
}
