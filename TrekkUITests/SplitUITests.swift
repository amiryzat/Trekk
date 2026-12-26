import XCTest

@MainActor final class SplitUITests: XCTestCase {
    func testOpenScannerAndManualEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.appearance", "light"]
        app.launch()
        let splits = app.buttons["Bill Splits"].firstMatch
        XCTAssertTrue(splits.waitForExistence(timeout: 8))
        if !splits.isHittable { app.swipeUp() }
        splits.tap()
        app.buttons["Scan Receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Import Receipt Image"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["New Split"].firstMatch.tap()
        let title = app.textFields["Bill title"].firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 4))
        title.tap()
        title.typeText("Synthetic lunch")
        app.swipeUp(velocity: 400)
        app.buttons["Add person"].firstMatch.tap()
        XCTAssertTrue(app.textFields["Name"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Save"].firstMatch.isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Discard"].firstMatch.tap()
    }
}
