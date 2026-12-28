import XCTest

@MainActor
final class ReleaseNotesUITests: XCTestCase {
    func testUpdateScrollsAndStaysAcknowledgedOnRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.update.acknowledged", "161"]
        app.launch()
        let done = app.buttons["Continue"]
        XCTAssertTrue(done.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["What's New"].exists)
        for _ in 0..<4 where !app.staticTexts["Build 162"].isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(app.staticTexts["Build 162"].isHittable)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = "What's New · skipped builds"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: 5))
        app.terminate()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 8))
        XCTAssertFalse(done.waitForExistence(timeout: 2))

        app.tabBars.buttons["More"].tap()
        let appearance = app.buttons["appearance-setting"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 5))
        if appearance.value as? String != "Light" { appearance.tap() }
        let history = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "What's New")).firstMatch
        for _ in 0..<5 where !history.isHittable { app.swipeUp() }
        XCTAssertTrue(history.isHittable)
        history.tap()
        XCTAssertTrue(app.staticTexts["What's New"].waitForExistence(timeout: 5))
        XCTAssertFalse(done.exists)
        let light = XCTAttachment(screenshot: app.screenshot())
        light.name = "What's New history · Light"
        light.lifetime = .keepAlways
        add(light)
    }
}
