import XCTest

extension XCUIApplication {
    /// The page has no tab: Home's Recent Activity opens it.
    func openTransactions() {
        tabBars.buttons["Home"].tap()
        let view = buttons["View history"]
        for _ in 0..<5 where !(view.exists && view.isHittable && view.frame.maxY < frame.maxY - 110) { swipeUp() }
        view.tap()
        XCTAssertTrue(navigationBars["Transactions"].waitForExistence(timeout: 5))
    }

    /// Back with a swipe from the edge of the screen.
    func swipeBack() {
        coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)), withVelocity: 700, thenHoldForDuration: 0)
    }

    /// The middle page of the period panel.
    var period: XCUIElement { buttons.matching(NSPredicate(format: "label BEGINSWITH 'Period,'")).firstMatch }
}

/// Synthetic data only. Run solely on the dedicated Trekk UITest simulator.
@MainActor
final class PeriodPanelUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    func testPeriodsAndFiltersOnBothPages() {
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Panel test")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Add"].tap()
        let amount = app.textFields["Amount in ringgit"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("12.34")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))

        // Transactions lies over the tab bar and has a + of its own.
        app.openTransactions()
        XCTAssertFalse(app.tabBars.buttons["Home"].exists, "the tabs behind are still read out")
        XCTAssertFalse(app.buttons["View history"].exists)
        XCTAssertTrue(app.buttons["Add transaction"].isHittable)
        XCTAssertTrue(app.staticTexts["RM12.34"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.period.label, "Period, This month")
        XCTAssertFalse(app.buttons["Later"].isEnabled)

        // Swiping right shows the last 30 days, and swiping back the month again.
        app.period.swipeRight()
        XCTAssertTrue(app.buttons["Last 30 days"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Last 30 days"].isSelected)
        app.buttons["Last 7 days"].tap()
        XCTAssertTrue(app.buttons["Last 7 days"].isSelected)
        shoot("Last days")
        app.buttons["Last 30 days"].swipeLeft()
        XCTAssertTrue(app.period.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM12.34"].waitForExistence(timeout: 5))
        app.period.tap()
        app.buttons["All time"].tap()
        XCTAssertEqual(app.period.label, "Period, All time")
        app.period.tap()
        app.buttons["This year"].tap()
        app.period.swipeLeft()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        shoot("Own dates")

        // The filters follow the finger up, and go down with a tap on the page behind.
        let bar = app.buttons["Filters"], closed = bar.frame.minY
        let expense = app.buttons["Expense"].firstMatch
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0)).withOffset(CGVector(dx: 0, dy: bar.frame.midY))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.4)), withVelocity: 600, thenHoldForDuration: 0.2)
        XCTAssertTrue(expense.waitForExistence(timeout: 5))
        XCTAssertLessThan(bar.frame.minY, closed - 200)
        shoot("Filters")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.15)).tap()
        XCTAssertTrue(expense.waitForNonExistence(timeout: 5))
        XCTAssertEqual(bar.frame.minY, closed, accuracy: 1)
        app.swipeBack()
        XCTAssertTrue(app.tabBars.buttons["Home"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Home"].isSelected)

        // More opens it too, and it starts on this month again.
        app.tabBars.buttons["More"].tap()
        if app.navigationBars["Accounts"].exists { app.navigationBars["Accounts"].buttons.element(boundBy: 0).tap() }
        app.buttons["Transactions, Everything you've logged"].tap()
        XCTAssertTrue(app.period.waitForExistence(timeout: 5))
        XCTAssertEqual(app.period.label, "Period, This month")
        app.swipeBack()
        XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 5))

        // Statistics: every card has a page, and both share what is filtered.
        app.tabBars.buttons["Statistics"].tap()
        card("SPENDING").tap()
        XCTAssertTrue(app.navigationBars["Spending"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.tabBars.buttons["Statistics"].exists)
        app.buttons["Earlier"].tap()
        XCTAssertTrue(app.staticTexts["No spending in this period"].waitForExistence(timeout: 5))
        let before = app.period.label
        app.swipeBack()
        XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.period.label, before)
        app.buttons["Later"].tap()
        XCTAssertTrue(card("SPENDING").label.contains("RM12.34"), card("SPENDING").label)
        for title in ["Balance", "Income", "Cash Flow"] {
            card(title.uppercased()).tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 5))
            shoot(title)
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Statistics"].waitForExistence(timeout: 5))
        }
    }

    private func card(_ title: String) -> XCUIElement {
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), title)
        return card
    }

    private func shoot(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
