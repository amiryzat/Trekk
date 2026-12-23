import XCTest

/// Opens Backup & Sync in both states that need no login. It never signs in.
final class CloudSyncUITests: XCTestCase {
    @MainActor func testScreenOpensAndTrekkWorksWithoutAnAccount() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.welcomed", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        XCTAssertTrue(app.staticTexts["Optional Google login"].waitForExistence(timeout: 10))
        app.staticTexts["Backup & Sync"].tap()
        XCTAssertTrue(app.buttons["Continue with Google"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Log Out"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "backup-sync"; shot.lifetime = .keepAlways
        add(shot)
    }
}
