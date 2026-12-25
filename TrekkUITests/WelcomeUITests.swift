import XCTest

/// The page for first-time users. Needs a store without data, so delete Trekk from the "Trekk UITest" simulator first
/// (`simctl uninstall`). Don't erase the simulator right before: a new one doesn't show the notification question at
/// first, whichever way Trekk asks.
/// It never signs in.
final class WelcomeUITests: XCTestCase {
    @MainActor func testEveryPageThenSkipOnce() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        let skip = app.buttons["Continue without an account"]
        XCTAssertTrue(skip.waitForExistence(timeout: 10), "Delete the app first: this phone already has data")
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        XCTAssertTrue(app.staticTexts["Trekk"].exists)
        XCTAssertTrue(app.buttons["Continue with Google"].exists)
        // Log In and Create Account are pages of their own, and each leads to the other while the keyboard is up.
        app.buttons["Log In"].tap()
        XCTAssertTrue(app.staticTexts["Welcome back"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Continue with Google"].exists)
        XCTAssertFalse(app.buttons["Log In"].isEnabled)
        app.textFields["Username or email"].typeText("zz synthetic")
        XCTAssertTrue(app.buttons["Forgot password?"].isHittable)
        app.buttons["Create account"].tap()
        XCTAssertTrue(app.secureTextFields["Repeat password"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Create Account"].isEnabled)
        try checkPasswordField(app)
        app.buttons["Log in instead"].tap()
        XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 5))
        app.buttons["Forgot password?"].tap()
        XCTAssertTrue(app.buttons["Send Reset Email"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 5))
        // Closing Trekk in the middle is no way around signing in.
        app.terminate()
        app.launch()
        XCTAssertTrue(skip.waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
        app.buttons["Create Account"].tap()
        XCTAssertTrue(app.secureTextFields["Repeat password"].waitForExistence(timeout: 5))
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

    /// One backspace is one character, also right after coming back to the field, and the eye changes nothing else.
    @MainActor private func checkPasswordField(_ app: XCUIApplication) throws {
        func field() -> XCUIElement { app.secureTextFields["Password"].exists ? app.secureTextFields["Password"] : app.textFields["Password"] }
        func shown() -> String { app.textFields["Password"].exists ? app.textFields["Password"].value as? String ?? "" : "hidden" }
        let eye = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' password' AND (label BEGINSWITH 'Show' OR label BEGINSWITH 'Hide')")).firstMatch
        let delete = app.keys["delete"]
        field().tap()
        field().typeText("abcdef")
        XCTAssertEqual(shown(), "hidden")
        app.secureTextFields["Repeat password"].tap()
        app.typeText("x")
        field().tap()
        delete.tap()
        eye.tap()
        XCTAssertEqual(shown(), "abcde")
        XCTAssertEqual(app.secureTextFields["Repeat password"].value as? String, "•")
        // The cursor at the start: what is typed there stays there, whichever way the text shows.
        field().coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
        app.typeText("1")
        eye.tap()
        app.typeText("23")
        delete.tap()
        eye.tap()
        XCTAssertEqual(shown(), "12abcde")
        eye.tap()
    }
}
