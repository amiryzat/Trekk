import XCTest

/// Opens Backup & Sync in both states that need no login. It never signs in.
final class CloudSyncUITests: XCTestCase {
    @MainActor func testScreenOpensAndTrekkWorksWithoutAnAccount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.welcomed", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        let sync = app.buttons["Backup & Sync, Off"]
        XCTAssertTrue(app.staticTexts["Guest"].waitForExistence(timeout: 10))
        while !sync.isHittable { app.swipeUp() }
        sync.tap()
        XCTAssertTrue(app.buttons["Create Account"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Sign Out"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "backup-sync"; shot.lifetime = .keepAlways
        add(shot)
        app.buttons["Create Account"].tap()
        XCTAssertTrue(app.secureTextFields["Repeat password"].waitForExistence(timeout: 10))
        app.buttons["Back"].tap()
        app.buttons["Not now"].tap()
        // A guest signs in from Profile as well, without a detour through Backup & Sync.
        app.tabBars.buttons["More"].tap()
        let profile = app.buttons["profile-setting"]
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.tap()
        XCTAssertTrue(app.buttons["Log In"].waitForExistence(timeout: 10))
        app.buttons["Log In"].tap()
        XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 10))
        app.buttons["Back"].tap()
        app.buttons["Not now"].tap()
        XCTAssertTrue(app.tabBars.buttons["More"].waitForExistence(timeout: 10))
    }
}
