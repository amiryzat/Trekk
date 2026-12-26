import XCTest

/// Choosing a category in the transaction form. Synthetic data, on a fresh install.
final class CategoryPickerUITests: XCTestCase {
    @MainActor func testACategoryFromTheIconsAndASubcategoryFromTheSearch() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test bank")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))

        app.tabBars.buttons["Add"].tap()
        let row = app.buttons["Category"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.tap()
        app.buttons["Personal Care"].tap()
        XCTAssertTrue(app.buttons["Haircut"].waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Personal Care")

        row.tap()
        app.textFields["Search"].tap()
        app.textFields["Search"].typeText("maint")
        app.buttons["Car Maintenance, Transport"].tap()
        XCTAssertTrue(app.navigationBars["Category"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Transport")
        XCTAssertTrue(app.buttons["Car Maintenance"].isSelected)
        XCTAssertFalse(app.buttons["Haircut"].exists)

        row.tap()
        app.buttons["None"].tap()
        XCTAssertTrue(app.buttons["Car Maintenance"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "None")
    }
}
