import XCTest

/// The sign-in pages. Needs a store without data, so delete Trekk from the "Trekk UITest" simulator first
/// (`simctl uninstall`). Don't erase the simulator right before: a new one doesn't show the notification question at
/// first, whichever way Trekk asks.
final class WelcomeUITests: XCTestCase {
    private let signUp = "Sign up"

    /// Asks the server only whether an address is free. No account is made.
    @MainActor func testEveryPageAndNoWayAround() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.login.emailCodes", "NO"]  // or the server sends a real one
        app.launch()
        XCTAssertTrue(app.buttons["Sign in with Google"].waitForExistence(timeout: 10), "Delete the app first: this phone is signed in")
        XCTAssertTrue(app.buttons[signUp].wait(for: \.isHittable, toEqual: true, timeout: 5))  // the app is still opening
        shoot(app, "start")
        XCTAssertFalse(app.keyboards.firstMatch.exists)
        app.buttons["Sign In"].tap()
        XCTAssertTrue(app.staticTexts["Enter your email or username."].waitForExistence(timeout: 5))
        app.textFields["Email or username"].tap()
        app.textFields["Email or username"].typeText("zz.synthetic@example.com")
        XCTAssertTrue(app.buttons["Forgot password?"].isHittable)
        shoot(app, "sign-in")
        // The address comes along, and each page leads to the other while the keyboard is up.
        app.buttons[signUp].tap()
        XCTAssertTrue(app.staticTexts["Create Account"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Email"].value as? String, "zz.synthetic@example.com")
        XCTAssertTrue(app.buttons["Sign in"].isHittable)
        app.buttons["Sign in"].tap()
        XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 5))
        app.buttons["Forgot password?"].tap()
        XCTAssertTrue(app.buttons["Send Reset Email"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 5))
        // Closing Trekk in the middle is no way around signing in.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["Sign in with Google"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.tabBars.firstMatch.exists)

        // Email, password, username. Going back keeps what was typed.
        app.buttons[signUp].tap()
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 5))
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Enter your email."].waitForExistence(timeout: 5))
        app.textFields["Email"].typeText("zz.synthetic@example.com")
        XCTAssertTrue(part(1, of: app).exists)
        shoot(app, "email")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.secureTextFields["Confirm password"].waitForExistence(timeout: 20))
        XCTAssertTrue(part(2, of: app).exists)
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Enter a password."].waitForExistence(timeout: 5))
        try checkPasswordField(app)
        shoot(app, "password")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Use at least 8 characters."].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Sign In"].waitForExistence(timeout: 5))
        app.buttons[signUp].tap()
        fill(app, email: nil, password: "zz-pass8")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.textFields["Username"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Sign Up"].exists && part(3, of: app).exists)
        shoot(app, "username")
        app.buttons["Back"].tap()
        XCTAssertTrue(app.secureTextFields["Confirm password"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Continue"].exists)
        app.buttons["Back"].tap()
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(app.buttons["Sign In"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    /// A real account from sign-up to deletion, only when asked for: TEST_RUNNER_TREKK_LIVE_SIGNUP=1.
    @MainActor func testARealAccount() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TREKK_LIVE_SIGNUP"] != nil)
        continueAfterFailure = false
        let stamp = String(Int(Date.now.timeIntervalSince1970), radix: 36), email = "zz.\(stamp)@example.com"
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.login.emailCodes", "NO"]  // or the server sends a real one
        app.launch()
        XCTAssertTrue(app.buttons[signUp].wait(for: \.isHittable, toEqual: true, timeout: 15))
        sleep(1)  // the page is still settling
        app.buttons[signUp].tap()
        fill(app, email: email, password: "zz-pass8")
        app.buttons["Continue"].tap()
        let name = app.textFields["Username"]
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        XCTAssertEqual(name.value as? String, "zz.\(stamp)")
        app.buttons["Sign Up"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if system.buttons["Don’t Allow"].waitForExistence(timeout: 30) { system.buttons["Don’t Allow"].tap() }
        let more = app.tabBars.buttons["More"]
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        openProfile(app)
        XCTAssertTrue(app.staticTexts["\(email)\nNot verified"].exists)
        XCTAssertTrue(app.buttons["Change Password, On"].waitForExistence(timeout: 20))
        shoot(app, "security")
        while !app.buttons["Sign Out"].isHittable { app.swipeUp() }
        app.buttons["Sign Out"].tap()
        app.alerts.buttons["Sign Out"].tap()
        XCTAssertTrue(app.staticTexts["Welcome back"].waitForExistence(timeout: 20))
        XCTAssertFalse(app.tabBars.firstMatch.exists)

        app.textFields["Email or username"].tap()
        app.textFields["Email or username"].typeText(email.uppercased())
        app.secureTextFields["Password"].tap()
        app.typeText("zz-pass8")
        app.buttons["Sign In"].tap()
        XCTAssertTrue(more.waitForExistence(timeout: 30))
        openProfile(app)
        while !app.buttons["Delete Account"].isHittable { app.swipeUp() }
        app.buttons["Delete Account"].tap()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
        shoot(app, "delete")
        app.buttons["Delete"].tap()
        // The phone's own unlock comes first. A simulator takes any passcode.
        let passcode = XCUIApplication(bundleIdentifier: "com.apple.springboard").secureTextFields.firstMatch
        if passcode.waitForExistence(timeout: 5) { passcode.typeText("1\n") }
        XCTAssertTrue(app.buttons["Sign in with Google"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.tabBars.firstMatch.exists)
    }

    @MainActor private func openProfile(_ app: XCUIApplication) {
        // "Save Password?" and the logo can still lie over Home. Tapping answers iOS's question.
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for _ in 0..<15 where !app.buttons["profile-setting"].exists {
            for host in [app, system] where host.buttons["Not Now"].exists { host.buttons["Not Now"].tap() }
            if app.tabBars.buttons["More"].isHittable { app.tabBars.buttons["More"].tap() }
            sleep(1)
        }
        app.buttons["profile-setting"].tap()
        XCTAssertTrue(app.staticTexts["Email"].waitForExistence(timeout: 20))
    }

    @MainActor private func fill(_ app: XCUIApplication, email: String?, password: String) {
        XCTAssertTrue(app.textFields["Email"].waitForExistence(timeout: 5))
        if let email { app.textFields["Email"].typeText(email) }
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.secureTextFields["Confirm password"].waitForExistence(timeout: 20))
        for field in ["Password", "Confirm password"] {
            app.secureTextFields[field].tap()
            closePasswordOffer(app)
            app.typeText(password)
        }
    }

    /// iOS offers a strong password in place of the keyboard, once there is an email.
    @MainActor private func closePasswordOffer(_ app: XCUIApplication) {
        let close = app.buttons["Close"].firstMatch
        if close.waitForExistence(timeout: 2) { close.tap() }
        XCTAssertTrue(app.keys["delete"].waitForExistence(timeout: 5))
    }

    @MainActor private func part(_ number: Int, of app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Step \(number) of 3")).firstMatch
    }

    @MainActor private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }

    /// One backspace is one character, also right after coming back to the field, and the eye changes nothing else.
    @MainActor private func checkPasswordField(_ app: XCUIApplication) throws {
        let title = "Password"
        func field() -> XCUIElement { app.secureTextFields[title].exists ? app.secureTextFields[title] : app.textFields[title] }
        func shown() -> String { app.textFields[title].exists ? app.textFields[title].value as? String ?? "" : "hidden" }
        let eye = app.buttons.matching(NSPredicate(format: "label ENDSWITH ' password' AND (label BEGINSWITH 'Show' OR label BEGINSWITH 'Hide')")).firstMatch
        let delete = app.keys["delete"]
        field().tap()
        closePasswordOffer(app)
        field().typeText("abcdef")
        XCTAssertEqual(shown(), "hidden")
        app.secureTextFields["Confirm password"].tap()
        app.typeText("x")
        field().tap()
        delete.tap()
        eye.tap()
        XCTAssertEqual(shown(), "abcde")
        XCTAssertEqual(app.secureTextFields["Confirm password"].value as? String, "•")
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
