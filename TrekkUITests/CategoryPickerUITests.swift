import XCTest

/// Choosing a category or subcategory in the transaction form, and changing them. Synthetic data, on a fresh install.
final class CategoryPickerUITests: XCTestCase {
    @MainActor private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        (picture.name, picture.lifetime) = (name, .keepAlways)
        add(picture)
    }

    @MainActor func testParentSubcategorySearchDraftAndEditing() {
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
        app.textFields["0.00"].firstMatch.tap()
        app.typeText("12.50")
        app.swipeUp()

        // The main category itself.
        row.tap()
        XCTAssertTrue(app.buttons["Life & Entertainment"].waitForExistence(timeout: 5))
        shot(app, "1 main")
        app.buttons["Life & Entertainment"].tap()
        XCTAssertTrue(app.buttons["Use Life & Entertainment"].waitForExistence(timeout: 5))
        shot(app, "2 subcategories")
        app.buttons["Use Life & Entertainment"].tap()
        XCTAssertTrue(app.navigationBars["Life & Entertainment"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Life & Entertainment")

        // A subcategory from the search, which says where it belongs.
        row.tap()
        app.textFields["Search"].tap()
        app.textFields["Search"].typeText("maint")
        XCTAssertTrue(app.buttons["Car Maintenance, Transport"].waitForExistence(timeout: 5))
        shot(app, "3 search")
        app.buttons["Car Maintenance, Transport"].tap()
        XCTAssertTrue(app.navigationBars["Category"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Car Maintenance, Transport")

        // From the icons, and still there after the app was ended.
        row.tap()
        app.buttons["Food"].tap()
        XCTAssertTrue(app.buttons["Fast Food"].waitForExistence(timeout: 5))
        app.buttons["Fast Food"].tap()
        XCTAssertTrue(app.navigationBars["Food"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Fast Food, Food")
        shot(app, "4 form")
        app.terminate()
        app.launch()
        app.tabBars.buttons["Add"].tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Fast Food, Food")
        app.buttons["Save"].tap()

        // The payment shows it, and opens with it.
        app.tabBars.buttons["Home"].tap()
        app.swipeUp()
        let payment = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Fast Food'")).firstMatch
        XCTAssertTrue(payment.waitForExistence(timeout: 5))
        shot(app, "5 home")
        payment.tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertEqual(row.value as? String, "Fast Food, Food")
        row.tap()
        app.buttons["Food"].tap()
        XCTAssertTrue(app.buttons["Fast Food"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Fast Food"].isSelected)
        shot(app, "6 chosen")
        app.navigationBars["Food"].buttons.firstMatch.tap()
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["Cancel"].firstMatch.tap()

        // Another name and icon for it in More, and the payment follows.
        app.tabBars.buttons["More"].tap()
        if app.navigationBars.buttons["More"].exists { app.navigationBars.buttons["More"].tap() }
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Categories'")).firstMatch.tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Food'")).firstMatch.tap()
        let icon = app.buttons["Icon for Fast Food"]
        for _ in 0..<5 where !icon.isHittable { app.swipeUp() }
        shot(app, "7 editor")
        icon.tap()
        XCTAssertTrue(app.buttons["flame"].waitForExistence(timeout: 5))
        shot(app, "8 icons")
        app.buttons["flame"].tap()
        let field = app.textFields.matching(NSPredicate(format: "value == 'Fast Food'")).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12) + "Burgers")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Save"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        app.swipeUp()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Burgers'")).firstMatch.waitForExistence(timeout: 5))
        shot(app, "9 renamed")
    }
}
