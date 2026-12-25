import XCTest

/// Synthetic data only. Run solely on the dedicated Trekk UITest simulator.
@MainActor
final class DateFilterAnimationUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testCalendarAndClearKeepTheSummaryAligned() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Motion test " + String(UUID().uuidString.prefix(6)))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Add"].tap()
        let amount = app.textFields["Amount in ringgit"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("12.34")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        let viewHistory = app.buttons["View history"]
        if !viewHistory.isHittable { app.swipeUp() }
        viewHistory.tap()
        XCTAssertTrue(app.tabBars.buttons["Transactions"].isSelected)
        let summary = app.staticTexts["Spending by Category"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        let collapsedY = summary.frame.minY
        let search = app.textFields["Search"]
        let searchBottom = search.frame.maxY
        attachment(app, name: "Collapsed")

        app.buttons["Filter by date"].tap()
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 5))
        XCTAssertGreaterThan(summary.frame.minY, collapsedY)
        XCTAssertGreaterThan(app.staticTexts["Date Range"].frame.minY, searchBottom)
        attachment(app, name: "Expanded")
        app.buttons["Clear"].tap()
        XCTAssertTrue(app.buttons["Filter by date"].waitForExistence(timeout: 5))
        XCTAssertEqual(summary.frame.minY, collapsedY, accuracy: 1)

        for _ in 0..<3 {
            app.buttons["Filter by date"].doubleTap()
            // A double-tap may coalesce into one activation; validate either endpoint before closing.
            if app.buttons["Hide date filter"].exists {
                XCTAssertGreaterThan(summary.frame.minY, collapsedY)
                XCTAssertGreaterThan(app.staticTexts["Date Range"].frame.minY, searchBottom)
                app.buttons["Hide date filter"].tap()
            }
            XCTAssertTrue(app.buttons["Filter by date"].waitForExistence(timeout: 5))
            XCTAssertEqual(summary.frame.minY, collapsedY, accuracy: 1)
        }
        attachment(app, name: "After repeated toggles")
    }

    private func attachment(_ app: XCUIApplication, name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
