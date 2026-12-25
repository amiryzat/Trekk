import XCTest

/// The page for first-time users. Needs a store without data, so delete Trekk from the "Trekk UITest" simulator first
/// (`simctl uninstall`). Don't erase the simulator right before: a new one doesn't show the notification question at
/// first, whichever way Trekk asks.
/// It never signs in.
final class WelcomeUITests: XCTestCase {
    @MainActor func testBothModesThenSkipOnce() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["Continue without an account"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "Delete the app first: this phone already has data")
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Trekk"].exists)
        XCTAssertTrue(app.buttons["Continue with Google"].exists)
        app.buttons["What gets uploaded?"].tap()
        app.alerts.buttons["OK"].tap()

        // The main button opens the form and then sends it. Nothing is sent here.
        app.buttons["Use a username"].tap()
        XCTAssertTrue(app.staticTexts["Welcome back"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Continue with Google"].exists)
        XCTAssertFalse(app.buttons["Log In"].isEnabled)
        app.textFields["Username or email"].typeText("zz synthetic")
        app.secureTextFields["Password"].tap()
        app.secureTextFields["Password"].typeText("synthetic-1")
        XCTAssertTrue(app.buttons["Log In"].isEnabled)
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Continue with Google"].waitForExistence(timeout: 5))
        XCTAssertTrue(skip.isHittable)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "welcome"; shot.lifetime = .keepAlways
        add(shot)
        // The notification question comes only after the page. Answered here, or the next install won't be asked.
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        XCTAssertFalse(system.buttons["Allow"].exists)
        skip.tap()
        XCTAssertTrue(system.buttons["Allow"].waitForExistence(timeout: 30))
        system.buttons["Don’t Allow"].tap()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 10))
        XCTAssertFalse(skip.exists)
    }
}
