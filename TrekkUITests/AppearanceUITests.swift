import XCTest

@MainActor
final class AppearanceUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testBothAppearancesAndRelaunch() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        addSampleExpense(in: app)
        let billName = addSampleBill(in: app)

        for mode in ["Dark", "Light"] {
            selectTab("More", in: app)
            let appearance = app.buttons["appearance-setting"]
            for _ in 0..<2 where !appearance.isHittable { app.swipeDown() }
            XCTAssertTrue(appearance.waitForExistence(timeout: 5))
            if appearance.value as? String != mode { appearance.tap() }
            XCTAssertEqual(appearance.value as? String, mode)
            capture("More · \(mode)", in: app)

            // From the top of the page down.
            for (label, title) in [("Accounts", "Accounts"), ("Categories", "Categories"), ("Recurring", "Recurring"),
                                   ("Smart Automation", "Smart Automation"), ("Review Inbox", "Review Inbox"),
                                   ("Scan Receipt", "Scan Receipt"), ("CSV Import & Export", "CSV Import & Export")] {
                let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
                for _ in 0..<3 where !row.isHittable { app.swipeUp() }
                XCTAssertTrue(row.isHittable, label)
                row.tap()
                let navigation = app.navigationBars[title]
                XCTAssertTrue(navigation.waitForExistence(timeout: 5))
                if title == "Categories" {
                    let food = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Food'")).firstMatch  // its subcategories follow
                    XCTAssertTrue(food.waitForExistence(timeout: 5))
                    food.swipeLeft()
                    app.buttons["Delete"].tap()
                    let move = app.buttons["Move & Delete"]
                    XCTAssertTrue(move.waitForExistence(timeout: 5))
                    capture("Category reassignment · \(mode)", in: app)
                    app.buttons["Cancel"].tap()
                    XCTAssertTrue(move.waitForNonExistence(timeout: 5))
                } else if title == "Accounts" {
                    checkForm("New account", openedBy: app.buttons["Add account"], mode: mode, in: app)
                } else if title == "Recurring" {
                    checkForm("New recurring", openedBy: navigation.buttons["Add recurring transaction"], mode: mode, in: app)
                }
                navigation.buttons.firstMatch.tap()
            }

            selectTab("Statistics", in: app)
            let filters = app.buttons["Filters"], expense = app.buttons["Expense"].firstMatch
            XCTAssertTrue(filters.waitForExistence(timeout: 5))
            filters.tap()
            XCTAssertTrue(expense.waitForExistence(timeout: 5))
            capture("Statistics · \(mode)", in: app)
            filters.tap()
            XCTAssertTrue(expense.waitForNonExistence(timeout: 5))
            app.openTransactions()
            capture("Transactions · \(mode)", in: app)
            app.swipeBack()
            XCTAssertTrue(app.tabBars.buttons["Goals"].waitForExistence(timeout: 5))

            selectTab("Goals", in: app)
            let addGoal = app.navigationBars["Goals"].buttons["Add"]
            for (action, title) in [("Add Budget", "New budget"), ("Add Savings Goal", "New goal")] {
                addGoal.tap()
                checkForm(title, openedBy: app.buttons[action], mode: mode, in: app)
            }
            let subscription = app.buttons["Add Subscription"]
            XCTAssertTrue(subscription.waitForExistence(timeout: 5))
            capture("Goals · \(mode)", in: app)
            subscription.tap()
            let form = app.navigationBars["Add Subscription"]
            XCTAssertTrue(form.waitForExistence(timeout: 5))
            capture("Subscription form · \(mode)", in: app)
            form.buttons["Back"].tap()

            selectTab("Home", in: app)
            let billsCard = app.buttons["open-bills"]
            XCTAssertTrue(billsCard.waitForExistence(timeout: 5))
            capture("Home · \(mode)", in: app)
            billsCard.tap()
            let bills = app.navigationBars["Bills & Debt"]
            XCTAssertTrue(bills.waitForExistence(timeout: 5))
            capture("Bills · \(mode)", in: app)
            app.buttons["Details"].tap()
            XCTAssertTrue(app.staticTexts["By account"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.staticTexts["No account set"].exists)
            capture("Bills by account · \(mode)", in: app)
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.staticTexts[billName].tap()
            let edit = app.navigationBars["Edit Subscription"]
            XCTAssertTrue(edit.waitForExistence(timeout: 5))
            let save = app.buttons["Save changes"]
            let delete = app.buttons["Delete Subscription"]
            XCTAssertFalse(save.isHittable)
            XCTAssertFalse(delete.isHittable)
            for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
            XCTAssertTrue(save.isHittable)
            XCTAssertTrue(delete.isHittable)
            XCTAssertGreaterThan(delete.frame.midY, save.frame.midY)
            XCTAssertEqual(delete.frame.midX, save.frame.midX, accuracy: 1)
            capture("Edit Subscription · \(mode)", in: app)
            edit.buttons["Back"].tap()
            bills.buttons["Done"].tap()
        }

        app.terminate()
        app.launch()
        selectTab("More", in: app)
        XCTAssertEqual(app.buttons["appearance-setting"].value as? String, "Light")
    }

    private func selectTab(_ name: String, in app: XCUIApplication) {
        let tab = app.tabBars.buttons[name]
        for _ in 0..<2 where !tab.isSelected { tab.tap() }
        XCTAssertTrue(tab.isSelected, name)
    }

    private func addSampleExpense(in app: XCUIApplication) {
        selectTab("More", in: app)
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Theme test " + String(UUID().uuidString.prefix(6)))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        app.navigationBars["Accounts"].buttons.firstMatch.tap()

        app.tabBars.buttons["Add"].tap()
        let amount = app.textFields["Amount in ringgit"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("12.30")
        let merchant = app.textFields["Merchant (optional)"]
        for _ in 0..<3 where !merchant.isHittable { app.swipeUp() }
        merchant.tap()
        merchant.typeText("Synthetic theme cafe")
        app.navigationBars["New transaction"].buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))
    }

    private func addSampleBill(in app: XCUIApplication) -> String {
        selectTab("Home", in: app)
        app.buttons["open-bills"].tap()
        let bills = app.navigationBars["Bills & Debt"]
        XCTAssertTrue(bills.waitForExistence(timeout: 5))
        bills.buttons["Add"].tap()
        let name = app.textFields["e.g. Netflix, Spotify, Gym"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        let billName = "Theme bill " + String(UUID().uuidString.prefix(6))
        name.typeText(billName)
        let amount = app.textFields["Amount in ringgit"]
        amount.tap()
        amount.typeText("23.40")
        let addSubscription = app.buttons["Add Subscription"]
        for _ in 0..<5 where !addSubscription.isHittable { app.swipeUp() }
        addSubscription.tap()
        XCTAssertTrue(bills.buttons["Done"].waitForExistence(timeout: 5))
        bills.buttons["Done"].tap()
        return billName
    }

    private func checkForm(_ title: String, openedBy button: XCUIElement, mode: String, in app: XCUIApplication) {
        button.tap()
        let form = app.navigationBars[title]
        XCTAssertTrue(form.waitForExistence(timeout: 5))
        capture("\(title) · \(mode)", in: app)
        form.buttons["Cancel"].tap()
        XCTAssertTrue(form.waitForNonExistence(timeout: 5))
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
