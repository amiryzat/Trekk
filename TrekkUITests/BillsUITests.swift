import XCTest

/// Synthetic data only. Run on the dedicated Trekk UITest simulator.
@MainActor
final class BillsUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testHomeBillsCanRecordAndUndoAnExpense() {
        let app = XCUIApplication()
        app.launch()
        let suffix = String(UUID().uuidString.prefix(6))
        let account = "Bills test \(suffix)"
        let service = "Test bill \(suffix)"

        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(account)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[account].waitForExistence(timeout: 5))

        app.tabBars.buttons["Home"].tap()
        let openBills = app.buttons["open-bills"]
        XCTAssertTrue(openBills.waitForExistence(timeout: 5))
        openBills.tap()
        let bills = app.navigationBars["Bills"]
        XCTAssertTrue(bills.waitForExistence(timeout: 5))
        app.buttons["Next month"].tap()
        app.buttons["Previous month"].tap()
        bills.buttons["Add"].tap()

        let serviceName = app.textFields["e.g. Netflix, Spotify, Gym"]
        XCTAssertTrue(serviceName.waitForExistence(timeout: 5))
        serviceName.tap()
        serviceName.typeText(service)
        let amount = app.textFields["Amount in ringgit"]
        amount.tap()
        amount.typeText("12.30")
        let mode = app.buttons["When I tick it"]
        for _ in 0..<4 where !mode.isHittable { app.swipeUp() }
        mode.tap()
        let accountChip = app.buttons[account]
        for _ in 0..<4 where !accountChip.isHittable { app.swipeUp() }
        accountChip.tap()
        app.buttons["Add Subscription"].tap()

        let unpaid = app.buttons["Mark \(service) paid"]
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        unpaid.tap()
        let undo = app.buttons["Undo payment for \(service)"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()
        app.tabBars.buttons["Transactions"].tap()
        XCTAssertTrue(app.staticTexts[service].waitForExistence(timeout: 5))

        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(app.staticTexts[service].waitForExistence(timeout: 5))
        XCTAssertFalse(undo.exists)
        app.staticTexts[service].tap()
        XCTAssertTrue(app.navigationBars["Edit Subscription"].waitForExistence(timeout: 5))
        app.navigationBars["Edit Subscription"].buttons["Back"].tap()

        app.tabBars.buttons["Home"].tap()
        openBills.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()
        app.tabBars.buttons["Transactions"].tap()
        XCTAssertTrue(app.staticTexts[service].waitForNonExistence(timeout: 5))
    }
}
