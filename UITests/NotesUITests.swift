import XCTest

final class NotesUITests: XCTestCase {
    @MainActor
    func testWriteFindAndTrashANote() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-reset-data"]
        app.launch()
        app.createVault("Garden")
        app.openVault("Garden")
        app.createNote("Beds")

        let editor = app.textViews["editor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        editor.tap()
        editor.typeText("# Spring\n\nPlant **peas** and see [[Seeds]].")
        capture("editor")
        app.buttons["Preview"].tap()
        XCTAssertTrue(app.staticTexts["Spring"].waitForExistence(timeout: 5))
        capture("preview")

        // The text survives a restart, so it was saved.
        app.navigationBars.buttons["Garden"].tap()
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.openVault("Garden")

        app.swipeDown()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("peas")
        XCTAssertTrue(app.staticTexts["Beds.md, line 3"].waitForExistence(timeout: 5))
        capture("search")
        app.staticTexts["Beds.md, line 3"].tap()
        XCTAssertTrue(app.staticTexts["Spring"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        search.buttons.firstMatch.tap()
        if app.buttons["close"].exists { app.buttons["close"].tap() }

        // A swipe, because a slow machine can turn a long press into a tap.
        app.staticTexts["Beds.md"].firstMatch.swipeLeft()
        app.buttons["Trash"].tap()
        app.alerts.buttons["Move to trash"].tap()
        XCTAssertTrue(app.staticTexts["Nothing here yet"].waitForExistence(timeout: 5))
    }
}
