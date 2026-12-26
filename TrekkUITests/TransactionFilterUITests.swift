import XCTest

/// Synthetic data only. Run solely on the dedicated Trekk UITest simulator.
@MainActor
final class TransactionFilterUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    func testFiltersCombineShowAndComeOffOneByOne() {
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Filter test")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        add("12.34")
        add("80.00")
        add("500.00", type: "Income")
        app.openTransactions()
        XCTAssertTrue(app.staticTexts["RM92.34"].waitForExistence(timeout: 5))  // spent this month

        // Type and amount together. The page counts while choosing, and the ring and the line follow.
        app.buttons["Filters"].tap()
        XCTAssertTrue(app.staticTexts["3 transactions"].waitForExistence(timeout: 5))
        chip("Expense").tap()
        XCTAssertTrue(app.staticTexts["2 transactions"].waitForExistence(timeout: 5))
        let least = app.textFields["Lowest in ringgit"]
        chip("Amount").tap()
        XCTAssertTrue(least.waitForExistence(timeout: 5))
        least.tap()
        least.typeText("50")
        XCTAssertTrue(app.staticTexts["1 transaction"].waitForExistence(timeout: 5))
        shoot("Filters")
        app.buttons["Filters"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        sleep(1)  // the panel has slid down
        XCTAssertTrue(app.staticTexts["RM80.00"].waitForExistence(timeout: 5))
        shoot("Two filters")

        // Off one by one.
        app.buttons["Remove filter RM50.00 or more"].tap()
        XCTAssertTrue(app.staticTexts["RM92.34"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["2 transactions"].firstMatch.exists)
        app.buttons["Remove filter Expense"].tap()
        XCTAssertTrue(app.buttons["Clear filters"].waitForNonExistence(timeout: 5))

        // Income has its own ring. Saved with a name, it comes back in one tap.
        app.buttons["Filters"].tap()
        XCTAssertTrue(chip("Income").waitForExistence(timeout: 5))
        chip("Income").tap()
        let title = app.textFields["Name (optional)"]
        chip("Saved filters").tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("My income")
        app.buttons["Save Filter"].tap()
        app.buttons["Filters"].tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5))
        sleep(1)
        XCTAssertTrue(app.staticTexts["Income by Category"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM500.00"].exists)
        app.buttons["Clear filters"].tap()
        XCTAssertTrue(app.staticTexts["Spending by Category"].waitForExistence(timeout: 5))
        app.buttons["Filters"].tap()
        XCTAssertTrue(chip("Saved filters").waitForExistence(timeout: 5))
        chip("Saved filters").tap()
        let saved = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'My income'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 5))
        saved.tap()
        sleep(1)
        XCTAssertTrue(app.staticTexts["Income by Category"].waitForExistence(timeout: 5))
        app.buttons["Clear filters"].tap()

        // Nothing last month. The panel goes back to all time.
        app.buttons["Earlier"].tap()
        XCTAssertTrue(app.staticTexts["No transactions found"].waitForExistence(timeout: 5))
        shoot("Nothing found")
        XCTAssertFalse(app.buttons["Show All Time"].exists)
        app.period.tap()
        app.buttons["All time"].tap()
        XCTAssertTrue(app.staticTexts["RM92.34"].waitForExistence(timeout: 5))

        // A part of the ring opens as the payments in it.
        app.buttons.matching(NSPredicate(format: "label ENDSWITH '%'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Clear filters"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM92.34"].exists)
        app.buttons["Clear filters"].tap()

        // The search counts as a filter too.
        let search = app.textFields["Search"]
        search.tap()
        search.typeText("80.00")
        XCTAssertTrue(app.staticTexts["1 transaction"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["RM80.00"].exists)
    }

    private func add(_ sen: String, type: String? = nil) {
        app.tabBars.buttons["Add"].tap()
        let amount = app.textFields["Amount in ringgit"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        if let type { app.buttons[type].firstMatch.tap() }
        amount.tap()
        amount.typeText(sen)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))
    }

    private func chip(_ label: String) -> XCUIElement { app.buttons[label].firstMatch }

    private func shoot(_ name: String) {
        let image = XCTAttachment(screenshot: app.screenshot())
        image.name = name
        image.lifetime = .keepAlways
        add(image)
    }
}
