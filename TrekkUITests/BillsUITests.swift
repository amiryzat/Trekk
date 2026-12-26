import XCTest

/// Synthetic data only. Run on the dedicated Trekk UITest simulator.
@MainActor
final class BillsUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testHomeBillsCanRecordAndUndoAnExpense() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        let suffix = String(UUID().uuidString.prefix(6))
        let account = "Bills test \(suffix)"
        let service = "Test bill \(suffix)"

        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(account)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", account + ",")).firstMatch.waitForExistence(timeout: 5))

        app.tabBars.buttons["Home"].tap()
        let openBills = app.buttons["open-bills"]
        XCTAssertTrue(openBills.waitForExistence(timeout: 5))
        openBills.tap()
        let bills = app.navigationBars["Bills & Debt"]
        XCTAssertTrue(bills.waitForExistence(timeout: 5))
        app.buttons["Next month"].tap()
        app.buttons["Previous month"].tap()
        bills.buttons["Add"].tap()

        let serviceName = app.textFields["e.g. Netflix, Spotify, Gym"]
        XCTAssertTrue(serviceName.waitForExistence(timeout: 5))
        let amount = app.textFields["Amount in ringgit"]
        amount.tap()
        amount.typeText("12.30")
        // The name last: its Return key closes the keyboard, which the number pad can't, so nothing below is covered.
        serviceName.tap()
        serviceName.typeText(service + "\n")
        let mode = app.buttons["When I tick it"]
        for _ in 0..<4 where !mode.isHittable { app.swipeUp() }
        mode.tap()
        let accountChip = app.buttons[account]
        for _ in 0..<4 where !accountChip.isHittable { app.swipeUp() }
        accountChip.tap()
        // The Goals card behind the form has a button of the same name, so only the one that can be tapped counts.
        func addSubscription() -> XCUIElement? {
            app.buttons.matching(identifier: "Add Subscription").allElementsBoundByIndex.first(where: \.isHittable)
        }
        for _ in 0..<5 where addSubscription() == nil { app.swipeUp() }
        XCTAssertNotNil(addSubscription())
        addSubscription()?.tap()

        let unpaid = app.buttons["Mark \(service) paid"]
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()

        app.tabBars.buttons["Goals"].tap()
        let subscriptionRow = app.staticTexts[service]
        XCTAssertTrue(subscriptionRow.waitForExistence(timeout: 5))
        subscriptionRow.tap()
        let editForm = app.navigationBars["Edit Subscription"]
        XCTAssertTrue(editForm.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "12.30")
        app.buttons["Clear amount"].tap()
        amount.tap()
        amount.typeText("23.45")
        let saveChanges = app.buttons["Save changes"]
        for _ in 0..<5 where !saveChanges.isHittable { app.swipeUp() }
        saveChanges.tap()
        XCTAssertTrue(editForm.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: service).count, 1)
        XCTAssertTrue(app.staticTexts["RM23.45"].exists)

        app.buttons["Add Subscription"].tap()
        let addForm = app.navigationBars["Add Subscription"]
        XCTAssertTrue(addForm.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.placeholderValue, "0.00")
        XCTAssertFalse(app.buttons["Clear amount"].exists)
        for _ in 0..<5 where addSubscription() == nil { app.swipeUp() }
        XCTAssertNotNil(addSubscription())
        addForm.buttons["Back"].tap()

        app.tabBars.buttons["Home"].tap()
        openBills.tap()
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        app.staticTexts[service].tap()
        XCTAssertTrue(editForm.waitForExistence(timeout: 5))
        XCTAssertEqual(amount.value as? String, "23.45")
        editForm.buttons["Back"].tap()
        unpaid.tap()
        let undo = app.buttons["Undo payment for \(service)"]
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()
        app.openTransactions()
        XCTAssertTrue(app.staticTexts[service].waitForExistence(timeout: 5))
        app.swipeBack()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
        app.swipeDown(velocity: .fast)

        app.tabBars.buttons["Home"].tap()
        openBills.tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 5))
        undo.tap()
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()
        // With no payments left, Home has no Recent Activity either.
        XCTAssertTrue(app.staticTexts[service].waitForNonExistence(timeout: 5))

        // More opens the same page, with both halves.
        app.tabBars.buttons["More"].tap()
        if app.navigationBars["Accounts"].exists { app.navigationBars["Accounts"].buttons.element(boundBy: 0).tap() }
        let row = app.buttons["Bills & Debt, Monthly checklist, PayLater and instalments"]
        for _ in 0..<5 where !row.isHittable { app.swipeUp() }
        row.tap()
        XCTAssertTrue(bills.waitForExistence(timeout: 5))
        XCTAssertTrue(unpaid.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        add(screenshot)
        app.segmentedControls.buttons["Debt"].tap()
        XCTAssertTrue(app.staticTexts["PayLater debt"].waitForExistence(timeout: 5))
        XCTAssertFalse(unpaid.exists)
        bills.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(row.waitForExistence(timeout: 5))
    }
}
