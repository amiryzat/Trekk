import XCTest

/// Someone whose login expired still has Home, and gets to the sign-in page and back. It never signs in.
final class CloudSyncUITests: XCTestCase {
    @MainActor func testAnExpiredLoginLeadsToSignInAndBack() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        for page in ["Backup & Sync, Off", "profile-setting"] {
            app.tabBars.buttons["More"].tap()
            let row = app.buttons[page]
            XCTAssertTrue(row.waitForExistence(timeout: 10))
            while !row.isHittable { app.swipeUp() }
            row.tap()
            XCTAssertTrue(app.buttons["Sign In"].waitForExistence(timeout: 10))
            XCTAssertFalse(app.buttons["Sign Out"].exists)
            app.buttons["Sign In"].tap()
            XCTAssertTrue(app.buttons["Forgot password?"].waitForExistence(timeout: 10))
            app.buttons["Back"].tap()
            app.buttons["Not now"].tap()
            XCTAssertTrue(app.tabBars.buttons["More"].waitForExistence(timeout: 10))
        }
    }
}
