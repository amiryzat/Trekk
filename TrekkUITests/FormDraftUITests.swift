import XCTest

/// Synthetic data only. Looking something up in another app must not lose what was typed into a form, also when iOS ends Trekk meanwhile.
@MainActor
final class FormDraftUITests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() async throws {
        continueAfterFailure = false
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
    }

    private func visitAnotherApp() {
        XCUIApplication(bundleIdentifier: "com.apple.Preferences").activate()
        sleep(3)  // long enough for iOS to put Trekk aside
        app.activate()
    }
    private func expect(_ field: String, _ text: String, line: UInt = #line) {
        // A form only has the rows near the screen.
        if !app.textFields[field].waitForExistence(timeout: 2) { app.swipeUp() }
        for _ in 0..<2 where !app.textFields[field].exists { app.swipeDown() }
        XCTAssertTrue(app.textFields[field].waitForExistence(timeout: 5), "form closed", line: line)
        XCTAssertEqual(app.textFields[field].value as? String, text, line: line)
    }
    private func type(_ text: String, _ field: String) {
        let field = app.textFields[field]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        for _ in 0..<4 where !field.isHittable { app.swipeUp() }
        field.tap(); field.typeText(text)
    }

    func testSubscription() {
        let name = "e.g. Netflix, Spotify, Gym", amount = "Amount in ringgit"
        func open() { app.tabBars.buttons["Goals"].tap(); app.buttons["Add Subscription"].firstMatch.tap() }
        let back = app.navigationBars["Add Subscription"].buttons["Back"]
        open(); back.tap()  // what a run that broke off left behind
        open(); expect(name, name)
        type("Draft check", name); type("12.9", amount)
        let yearly = app.buttons["Yearly"]
        for _ in 0..<3 where !yearly.isHittable { app.swipeUp() }
        yearly.tap()
        visitAnotherApp()
        XCTAssertTrue(yearly.waitForExistence(timeout: 5) && yearly.isSelected)
        app.swipeDown()
        expect(name, "Draft check"); expect(amount, "12.9")

        app.terminate(); app.launch(); open()
        expect(name, "Draft check"); expect(amount, "12.9")
        XCTAssertTrue(app.buttons["Yearly"].isSelected)

        // Saved once, and the next one starts empty.
        // The form makes its button only once it is near, and the page behind has some of the same name.
        var save: XCUIElement? { app.buttons.matching(identifier: "Add Subscription").allElementsBoundByIndex.last { $0.isHittable } }
        for _ in 0..<5 where save == nil { app.swipeUp() }
        save!.tap()
        XCTAssertTrue(app.textFields[name].waitForNonExistence(timeout: 5))
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Draft check'"))
        XCTAssertEqual(saved.count, 1)
        open(); expect(name, name)
        back.tap()

        saved.firstMatch.tap()
        let delete = app.buttons["Delete Subscription"].firstMatch
        for _ in 0..<5 where !delete.isHittable { app.swipeUp() }
        delete.tap()
        app.sheets.buttons["Delete Subscription"].firstMatch.tap()
        XCTAssertTrue(saved.firstMatch.waitForNonExistence(timeout: 5))
    }

    func testTransactionAndDiscard() {
        let shop = "Merchant (optional)", amount = "Amount in ringgit"
        // The + needs an account.
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        type("Payer \(Int.random(in: 1000...9999))", "Name")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()
        app.tabBars.buttons["Add"].tap()
        type("8.5", amount); type("Draft shop", shop)
        visitAnotherApp()
        expect(shop, "Draft shop"); expect(amount, "8.5")
        app.terminate(); app.launch()
        app.tabBars.buttons["Add"].tap()
        expect(shop, "Draft shop"); expect(amount, "8.5")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.textFields[shop].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Add"].tap()
        expect(shop, shop)
        // Pulled down counts as closed too.
        type("Pulled", shop)
        app.navigationBars["New transaction"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        XCTAssertTrue(app.textFields[shop].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Add"].tap()
        expect(shop, shop)
        app.buttons["Cancel"].tap()
    }

    func testAccountAndGoal() {
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        type("Draft bank", "Name")
        visitAnotherApp()
        expect("Name", "Draft bank")
        app.buttons["Cancel"].tap()

        app.tabBars.buttons["Goals"].tap()
        app.navigationBars["Goals"].buttons["Add"].tap()
        app.buttons["Add Savings Goal"].tap()
        let goal = app.textFields.firstMatch
        XCTAssertTrue(goal.waitForExistence(timeout: 5))
        goal.tap(); goal.typeText("Draft goal")
        visitAnotherApp()
        XCTAssertEqual(app.textFields.firstMatch.value as? String, "Draft goal")
        app.buttons["Cancel"].tap()
    }

    /// Forms over another sheet: iOS used to build them anew, and empty, when Trekk came back.
    func testFormsOverBillsAndDebt() {
        func open(_ button: String, _ option: String? = nil) {
            app.buttons[button].tap()
            if let option { app.buttons[option].tap() }
        }
        let page = app.navigationBars["Bills & Debt"]
        for _ in 0..<3 where !page.exists {  // a first tap can go to the question about notifications
            app.buttons["open-bills"].tap()
            _ = page.waitForExistence(timeout: 5)
        }
        page.buttons["Add"].tap()
        type("Draft check", "e.g. Netflix, Spotify, Gym")
        visitAnotherApp()
        expect("e.g. Netflix, Spotify, Gym", "Draft check")
        app.navigationBars["Add Subscription"].buttons["Back"].tap()

        app.buttons["Debt"].tap()
        open("Add loan or PayLater plan", "Loan or instalment (BNPL)")
        app.textFields.firstMatch.tap(); app.textFields.firstMatch.typeText("250")
        app.textFields["e.g. Atome, iPhone 15"].tap(); app.textFields["e.g. Atome, iPhone 15"].typeText("Draft plan")
        visitAnotherApp()
        expect("e.g. Atome, iPhone 15", "Draft plan")
        app.navigationBars["Loans & BNPL"].buttons["Add"].tap()

        // A form of a page behind it.
        let plan = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Draft plan' AND label CONTAINS 'remaining'")).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout: 5))
        for _ in 0..<4 where !plan.isHittable { app.swipeUp() }
        plan.tap()
        app.buttons["Record payment"].tap()
        type("Draft note", "Note (optional)")
        visitAnotherApp()
        expect("Note (optional)", "Draft note")
    }
}
