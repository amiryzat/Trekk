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
        app.buttons["Debt"].tap()
        XCTAssertTrue(app.buttons["Add loan or PayLater plan"].waitForExistence(timeout: 5))
    }

    private func openAdd(_ app: XCUIApplication, _ option: String) {
        app.buttons["Add loan or PayLater plan"].tap()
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
        openDebt(app)
        openAdd(app, "Loan or instalment (BNPL)")
        snap(app, "01-add-empty")
        let amount = app.textFields.firstMatch
        amount.tap()
        amount.typeText("300")
        let itemField = app.textFields["e.g. iPhone 15"]
        itemField.tap()
        itemField.typeText(item)
        app.staticTexts["AMOUNT FINANCED"].tap()
        snap(app, "02-add-filled")
        app.swipeUp()
        snap(app, "04-add-tenure-charges")
        app.swipeUp()
        snap(app, "05-add-schedule-options")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()

        XCTAssertTrue(app.staticTexts["Total owed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM300.00"].waitForExistence(timeout: 5))  // SPayLater's 3 months are free
        // Its card, not its next payment above.
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS 'remaining'", item)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        scrollTo(row, in: app)
        snap(app, "06-loans-card")
        row.tap()
        XCTAssertTrue(app.buttons["Manage plan"].waitForExistence(timeout: 5))
        snap(app, "07-plan-detail")
        app.buttons["Manage plan"].tap()
        app.buttons["Provider settings"].tap()
        XCTAssertTrue(app.staticTexts["Remind me before bills are due"].waitForExistence(timeout: 5) || app.switches["Remind me before bills are due"].exists)
        app.navigationBars.buttons["Cancel"].firstMatch.tap()
        // Part of an instalment, for this plan only.
        app.buttons["Record payment"].tap()
        XCTAssertTrue(app.navigationBars["Record payment"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[item].exists)
        app.buttons["Clear amount"].firstMatch.tap()
        let paidAmount = app.textFields.firstMatch
        paidAmount.tap()
        paidAmount.typeText("10")
        app.navigationBars["Record payment"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Record payment"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM290.00"].waitForExistence(timeout: 5))
        let schedule = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Schedule'")).firstMatch
        scrollTo(schedule, in: app)
        schedule.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'RM10.00 paid'")).firstMatch.waitForExistence(timeout: 5)
            || app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'RM10.00 paid'")).firstMatch.exists)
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
        let grab = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Running balance'")).firstMatch
        XCTAssertTrue(grab.waitForExistence(timeout: 5))
        snap(app, "10-two-loans")
        grab.tap()
        let pay = app.buttons["Record payment"]
        XCTAssertTrue(pay.waitForExistence(timeout: 5))
        snap(app, "11-provider")
        pay.tap()
        XCTAssertTrue(app.navigationBars["Record payment"].waitForExistence(timeout: 5))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Add this month's bill"].waitForExistence(timeout: 5))
        snap(app, "12-provider-paid")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        // Its line has nothing left, so it is folded away.
        scrollTo(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Nothing owed'")).firstMatch, in: app)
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
        app.buttons["Debt"].tap()
        XCTAssertTrue(app.staticTexts["Total owed"].waitForExistence(timeout: 5))
        snap(app, "13b-debt")
        let debtBill = app.buttons.matching(identifier: "paylater-bill").firstMatch
        scrollTo(debtBill, in: app)
        debtBill.tap()
        XCTAssertTrue(app.buttons["Manage plan"].waitForExistence(timeout: 5))  // one instalment opens its plan
        XCTAssertFalse(app.buttons["Debt"].isHittable)
        app.navigationBars.buttons.element(boundBy: 0).tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: 5))
        app.buttons["Bills"].tap()
        XCTAssertTrue(app.staticTexts["Left to pay"].waitForExistence(timeout: 5))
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
        XCTAssertTrue(app.buttons["Manage plan"].waitForExistence(timeout: 5))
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

    /// 0% on a plan of 12 months used to open again as 1.5% a month. Then the Goals card, and a schedule grouped another way from far down.
    func testFreePlanStaysFree() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["Goals"].tap()
        let add = app.buttons["Add plan"]
        if !add.waitForExistence(timeout: 3) { app.tabBars.buttons["Goals"].tap() }
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        snap(app, "goals-empty")
        add.tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5))
        app.buttons["TikTok PayLater"].tap()
        app.textFields.firstMatch.tap()
        app.textFields.firstMatch.typeText("1200")
        app.textFields["e.g. iPhone 15"].tap()
        app.textFields["e.g. iPhone 15"].typeText("Free plan")
        XCTAssertFalse(app.staticTexts["Down payment"].exists)
        app.staticTexts["AMOUNT FINANCED"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5)) // while it closes, a swipe goes too far
        let category = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category'")).firstMatch
        scrollTo(category, in: app)
        category.tap()
        app.buttons["Transport"].firstMatch.tap()
        app.buttons["Fuel"].firstMatch.tap()
        snap(app, "tiktok-form")
        let year = app.buttons["12 months"]
        let nine = app.buttons["9 months"]
        scrollTo(nine, in: app)
        nine.swipeLeft()
        XCTAssertTrue(year.isHittable)
        year.tap()
        XCTAssertTrue(year.isSelected)
        let free = app.buttons["0%"]
        scrollTo(free, in: app)
        XCTAssertFalse(free.isSelected)
        free.tap()
        snap(app, "tiktok-charges")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()

        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Free plan'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        sleep(1)
        snap(app, "goals-plan")
        row.tap()
        app.buttons["Manage plan"].tap()
        app.buttons["Edit plan"].tap()
        XCTAssertTrue(app.navigationBars["Edit plan"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category' AND label CONTAINS 'Fuel'")).firstMatch.exists)
        scrollTo(free, in: app)
        XCTAssertTrue(free.isSelected)
        snap(app, "edit-scrolled")
        app.navigationBars["Edit plan"].buttons["Cancel"].tap()
        app.navigationBars.buttons.element(boundBy: 0).tap()

        app.buttons["Bills & Debt"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Total owed"].waitForExistence(timeout: 5))
        snap(app, "debt")
        app.buttons["Full schedule"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Schedule"].waitForExistence(timeout: 5))
        snap(app, "schedule")
        // One plan: months to unfold and nothing to choose. The next month is open.
        XCTAssertFalse(app.buttons["Provider"].exists)
        let instalment = { (n: Int) in app.buttons.matching(NSPredicate(format: "label CONTAINS '\(n) of 12'")).firstMatch }
        XCTAssertTrue(instalment(1).exists)
        XCTAssertFalse(instalment(2).exists)
        app.buttons.matching(NSPredicate(format: "value == 'Collapsed'")).firstMatch.tap()
        XCTAssertTrue(instalment(2).waitForExistence(timeout: 5))
        sleep(1)
        snap(app, "schedule-unfolded")
        let all = app.buttons["Show all 12"]
        scrollTo(all, in: app)
        all.tap()
        scrollTo(app.buttons["Show less"], in: app)
        snap(app, "schedule-all")
        app.buttons["Show less"].tap()
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.navigationBars["Bills & Debt"].buttons.element(boundBy: 0).tap()

        // A second plan brings the choice.
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        sleep(1)
        add.tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5))
        app.buttons["Atome"].tap()
        app.textFields.firstMatch.tap()
        app.textFields.firstMatch.typeText("300")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForNonExistence(timeout: 5))
        app.buttons["Bills & Debt"].firstMatch.tap()
        app.buttons["Full schedule"].firstMatch.tap()
        let provider = app.buttons["Provider"]
        XCTAssertTrue(provider.waitForExistence(timeout: 5))
        snap(app, "schedule-two-plans")
        provider.tap()
        let tiktok = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'TikTok PayLater' AND value == 'Collapsed'")).firstMatch
        XCTAssertTrue(tiktok.waitForExistence(timeout: 5))
        XCTAssertFalse(instalment(1).exists)
        snap(app, "schedule-provider")
        tiktok.tap()
        XCTAssertTrue(instalment(12).waitForExistence(timeout: 5))
        sleep(1)
        snap(app, "schedule-provider-open")
    }
}
