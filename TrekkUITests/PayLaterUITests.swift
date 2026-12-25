import XCTest

/// Synthetic data only. Run on the dedicated Trekk UITest simulator. Walks the Loans & BNPL flow and keeps screenshots.
@MainActor
final class PayLaterUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication, up: Bool = true) {
        for _ in 0..<14 where !element.isHittable { up ? app.swipeUp() : app.swipeDown() }
    }

    /// Loans are in the Debt half of Bills & Debt.
    private func openDebt(_ app: XCUIApplication) {
        app.tabBars.buttons["Home"].tap()
        let card = app.buttons["open-bills"]
        for _ in 0..<4 where !card.isHittable { app.swipeUp() }
        card.tap()
        app.segmentedControls.buttons["Debt"].tap()
        XCTAssertTrue(app.staticTexts["PayLater debt"].waitForExistence(timeout: 5))
    }

    private func openAdd(_ app: XCUIApplication, _ option: String) {
        let add = app.buttons["Add loan or PayLater plan"]
        scrollTo(add, in: app)
        add.tap()
        app.buttons[option].tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5))
    }

    func testLoansAndBNPLFlow() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        let suffix = String(UUID().uuidString.prefix(4))
        let bank = "Bank \(suffix)"
        let item = "Phone \(suffix)"

        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText(bank)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", bank + ",")).firstMatch.waitForExistence(timeout: 5))

        let sheet = app.navigationBars["Bills & Debt"]
        // Instalment plan.
        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(app.buttons["Add Subscription"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Add loan or PayLater plan"].exists)
        openDebt(app)
        openAdd(app, "Loan or instalment (BNPL)")
        snap(app, "01-add-empty")
        let amount = app.textFields.firstMatch
        amount.tap()
        amount.typeText("300")
        let itemField = app.textFields["e.g. Atome, iPhone 15"]
        itemField.tap()
        itemField.typeText(item)
        app.staticTexts["AMOUNT FINANCED"].tap()
        snap(app, "02-add-filled")
        app.buttons["Compare rates"].tap()
        XCTAssertTrue(app.navigationBars["Compare rates"].waitForExistence(timeout: 5))
        snap(app, "03-compare")
        // By name: the page below the form has a navigation bar too.
        app.navigationBars["Compare rates"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5))
        app.swipeUp()
        snap(app, "04-add-tenure-charges")
        app.swipeUp()
        snap(app, "05-add-schedule-options")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()

        let row = app.staticTexts[item]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        scrollTo(row, in: app)
        snap(app, "06-loans-card")
        row.tap()
        XCTAssertTrue(app.staticTexts["Outstanding"].waitForExistence(timeout: 5))
        snap(app, "07-plan-detail")
        let settings = app.buttons["Provider settings, Due date, limits and reminders"]
        scrollTo(settings, in: app)
        settings.tap()
        XCTAssertTrue(app.staticTexts["Remind me before bills are due"].waitForExistence(timeout: 5) || app.switches["Remind me before bills are due"].exists)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        app.swipeUp()
        snap(app, "08-plan-detail-more")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Running balance.
        openAdd(app, "Postpaid plan (Grab PayLater, etc.)")
        app.buttons["Grab PayLater"].tap()
        let bill = app.textFields.firstMatch
        bill.tap()
        bill.typeText("45")
        app.staticTexts["BILL AMOUNT"].tap()
        snap(app, "09-running-balance-form")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()
        // Its row, not the account card of the same name on Home behind the page.
        let grab = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Running balance ·'")).firstMatch
        XCTAssertTrue(grab.waitForExistence(timeout: 5))
        snap(app, "10-two-loans")
        grab.tap()
        let pay = app.buttons["Pay RM45.00"]
        XCTAssertTrue(pay.waitForExistence(timeout: 5))
        snap(app, "11-provider")
        pay.tap()
        XCTAssertTrue(app.navigationBars["Record payment"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Add this month's bill"].waitForExistence(timeout: 5))
        snap(app, "12-provider-paid")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        // The bill that was just paid moves to Finished plans.
        scrollTo(app.staticTexts["Finished plans"], in: app)
        snap(app, "12b-finished")
        sheet.buttons["Done"].tap()

        // Bills checklist shows the plan's instalment.
        app.tabBars.buttons["Home"].tap()
        let openBills = app.buttons["open-bills"]
        scrollTo(openBills, in: app)
        openBills.tap()
        XCTAssertTrue(app.navigationBars["Bills & Debt"].waitForExistence(timeout: 5))
        app.buttons["Next month"].tap()
        snap(app, "13-bills-next-month")

        // The debt behind it is the other half of the same page, and the chosen month stays.
        XCTAssertFalse(app.buttons["open-debt"].exists)
        XCTAssertTrue(app.staticTexts[item].exists)
        app.segmentedControls.buttons["Debt"].tap()
        XCTAssertTrue(app.staticTexts["PayLater debt"].waitForExistence(timeout: 5))
        snap(app, "13b-debt")
        let debtBill = app.buttons.matching(identifier: "paylater-bill").firstMatch
        scrollTo(debtBill, in: app)
        debtBill.tap()
        XCTAssertTrue(app.staticTexts["In this bill"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.segmentedControls.buttons["Debt"].isHittable)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.segmentedControls.buttons["Bills"].tap()
        XCTAssertTrue(app.staticTexts["Remaining"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[item].exists)
        sheet.buttons["Done"].tap()

        // Other appearance.
        app.tabBars.buttons["More"].tap()
        if app.navigationBars["Accounts"].exists { app.navigationBars["Accounts"].buttons.element(boundBy: 0).tap() }
        let appearance = app.buttons["appearance-setting"]
        scrollTo(appearance, in: app, up: false)
        appearance.tap()
        openDebt(app)
        scrollTo(row, in: app)
        snap(app, "14-other-debt")
        row.tap()
        XCTAssertTrue(app.staticTexts["Outstanding"].waitForExistence(timeout: 5))
        snap(app, "15-other-plan-detail")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        openAdd(app, "Loan or instalment (BNPL)")
        snap(app, "16-other-add")
        app.navigationBars["Loans & BNPL"].buttons["Cancel"].tap()
        sheet.buttons["Done"].tap()
        app.tabBars.buttons["More"].tap()
        scrollTo(appearance, in: app, up: false)
        appearance.tap()
    }
}
