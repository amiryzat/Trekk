import XCTest

@MainActor final class SplitUITests: XCTestCase {
    func testOpenScannerAndManualEditor() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.appearance", "light"]
        app.launch()
        XCTAssertTrue(app.buttons["open-bills"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["Bill Splits"].firstMatch.exists)
        app.tabBars.buttons["More"].tap()
        let splits = app.buttons["Paybacks, Who owes you, and whom you owe"].firstMatch
        for _ in 0..<6 where !splits.exists || !splits.isHittable || splits.frame.maxY > app.frame.maxY - 110 {
            app.swipeUp(velocity: 600)
        }
        splits.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bill Splits'")).firstMatch.tap()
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
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Enter the total."].waitForExistence(timeout: 3))
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Discard"].firstMatch.tap()
    }
}
