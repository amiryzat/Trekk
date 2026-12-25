import XCTest

/// Types amounts into the transaction form the way a user does and checks the form stays open.
/// Run on a fresh simulator: it creates accounts and transactions in the app's real store.
@MainActor
final class AddTransactionUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testTypingAmountsKeepsFormOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()

        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        for name in ["Maybank", "TNG"] {
            app.buttons["Add account"].firstMatch.tap()
            let nameField = app.textFields["Name"]
            XCTAssertTrue(nameField.waitForExistence(timeout: 5))
            nameField.tap()
            nameField.typeText(name)
            app.buttons["Save"].tap()
            XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5), "account sheet did not close for \(name)")
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch.waitForExistence(timeout: 5), "account \(name) not listed")
        }

        app.tabBars.buttons["Home"].tap()
        // Home hides its navigation bar; the Bills card is always there.
        XCTAssertTrue(app.buttons["open-bills"].waitForExistence(timeout: 5), "Home tab did not appear")
        for amount in ["12.5", "50", "12.00"] {
            app.tabBars.buttons["Add"].tap()
            let field = app.textFields["Amount in ringgit"]
            XCTAssertTrue(field.waitForExistence(timeout: 5), "form did not open for \(amount)")
            field.tap()
            for ch in amount {
                field.typeText(String(ch))
                XCTAssertTrue(app.navigationBars["New transaction"].exists, "form closed after typing '\(ch)' of \(amount)")
            }
            app.buttons["Save"].tap()
            XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5), "form did not close after saving \(amount)")
        }
    }
}
