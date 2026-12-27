import XCTest

/// How the budgets share their card's width. Synthetic data, on a fresh install.
@MainActor
final class BudgetCardsUITests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() async throws { continueAfterFailure = false }

    private func card(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label MATCHES %@", "\(name), \\d+%")).firstMatch }

    private func add(_ category: String?, _ limit: String) {
        if !app.buttons["Add Budget"].exists { app.navigationBars["Goals"].buttons["Add"].tap() }  // the card has its own
        app.buttons["Add Budget"].firstMatch.tap()
        let amount = app.textFields["Monthly limit"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        if let category {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Applies to'")).firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Applies to"].waitForExistence(timeout: 5))
            sleep(1)
            // Not the tab of the same name behind the page.
            app.buttons.matching(identifier: category).allElementsBoundByIndex.last { $0.isHittable }!.tap()
            XCTAssertTrue(app.navigationBars["Applies to"].waitForNonExistence(timeout: 5))
        }
        amount.tap(); amount.typeText(limit)
        app.buttons["Save"].tap()
        XCTAssertTrue(amount.waitForNonExistence(timeout: 5))
        sleep(1)
    }

    private func drag(_ from: String, to: String) {
        XCTAssertTrue(card(from).isHittable)
        XCTAssertTrue(card(to).isHittable)
        card(from).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.55, thenDragTo: card(to).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        sleep(1)
    }

    /// Side by side, equally wide and tall, and together as wide as the card.
    private func expectRow(_ names: [String], width: CGFloat, line: UInt = #line) {
        let frames = names.map { card($0).frame }
        for frame in frames {
            XCTAssertEqual(frame.width, frames[0].width, accuracy: 1, line: line)
            XCTAssertEqual(frame.height, frames[0].height, accuracy: 1, line: line)
            XCTAssertEqual(frame.minY, frames[0].minY, accuracy: 1, line: line)
        }
        XCTAssertEqual(frames.last!.maxX - frames[0].minX, width, accuracy: 1, line: line)
    }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    func testPreviewAndPersistentDragOrder() {
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        let accounts = app.buttons["Accounts, Manage your accounts"]
        if !accounts.waitForExistence(timeout: 3) { app.tabBars.buttons["More"].tap() }  // the notification question took the first tap
        accounts.tap()
        app.buttons["Add account"].firstMatch.tap()
        app.textFields["Name"].tap(); app.textFields["Name"].typeText("Test bank")
        app.buttons["Save"].tap()
        for (words, category) in [("147.26", "Food"), ("85", "Transport")] {
            app.tabBars.buttons["Add"].tap()
            let amount = app.textFields["Amount in ringgit"]
            XCTAssertTrue(amount.waitForExistence(timeout: 5))
            amount.tap(); amount.typeText(words)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category'")).firstMatch.tap()
            app.buttons[category].firstMatch.tap()
            app.buttons["Use \(category)"].firstMatch.tap()
            app.buttons["Save"].tap()
            XCTAssertTrue(amount.waitForNonExistence(timeout: 5))
        }
        app.tabBars.buttons["Goals"].tap()

        add("Food", "100")
        let width = card("Food").frame.width
        XCTAssertGreaterThan(width, app.frame.width - 100)
        XCTAssertEqual(card("Food").value as? String, "Spent RM147.26 of RM100.00. Over by RM47.26")
        shot("1")
        add("Transport", "100"); expectRow(["Food", "Transport"], width: width)
        XCTAssertTrue((card("Transport").value as? String)?.hasPrefix("Spent RM85.00 of RM100.00. Almost used up.") == true)
        shot("2")
        add("Shopping", "1200"); expectRow(["Food", "Shopping", "Transport"], width: width)
        XCTAssertFalse(app.buttons["Show more"].exists)
        shot("3")
        add(nil, "2000")
        expectRow(["Overall budget", "Food"], width: width)
        expectRow(["Shopping"], width: width)
        XCTAssertTrue(app.buttons["Show more"].exists)
        XCTAssertFalse(card("Transport").exists)
        shot("4")
        add("Home", "50")
        expectRow(["Overall budget", "Food"], width: width)
        expectRow(["Home"], width: width)
        XCTAssertFalse(card("Shopping").exists)
        XCTAssertFalse(card("Transport").exists)
        drag("Home", to: "Overall budget")
        expectRow(["Home", "Overall budget"], width: width)
        XCTAssertLessThan(card("Home").frame.minX, card("Overall budget").frame.minX)
        expectRow(["Food"], width: width)
        shot("Collapsed")
        app.buttons["Show more"].tap(); sleep(1)
        expectRow(["Food", "Shopping"], width: width)
        app.swipeUp(); sleep(1)  // the last card is behind the tab bar
        expectRow(["Transport"], width: width)
        // From the wide last card over every other one and back: nothing has moved.
        let before = ["Home", "Overall budget", "Food", "Shopping", "Transport"].map { card($0).frame }
        let start = card("Transport").coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.55, thenDragTo: card("Home").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: 250, thenHoldForDuration: 0.7)
        sleep(1)
        expectRow(["Transport", "Home"], width: width)
        expectRow(["Overall budget", "Food"], width: width)
        expectRow(["Shopping"], width: width)
        drag("Transport", to: "Shopping")
        XCTAssertEqual(before, ["Home", "Overall budget", "Food", "Shopping", "Transport"].map { card($0).frame })
        drag("Shopping", to: "Food")
        XCTAssertLessThan(card("Shopping").frame.minX, card("Food").frame.minX)
        shot("Expanded")
        app.buttons["Show less"].tap(); sleep(1)
        XCTAssertFalse(card("Transport").exists)
        XCTAssertFalse(card("Food").exists)
        expectRow(["Shopping"], width: width)
        app.terminate()
        app.launchArguments += ["-trekk.appearance", "light"]
        app.launch()
        app.tabBars.buttons["Goals"].tap()
        XCTAssertTrue(card("Shopping").waitForExistence(timeout: 5))
        expectRow(["Home", "Overall budget"], width: width)
        expectRow(["Shopping"], width: width)
        XCTAssertFalse(card("Food").exists)
        app.buttons["Show more"].tap()
        sleep(1)
        shot("Expanded Light")
        card("Food").tap()
        XCTAssertTrue(app.buttons["Edit Budget"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'RM147.26'")).firstMatch.waitForExistence(timeout: 5))
        sleep(1)
        shot("Budget page")
        app.buttons["Edit Budget"].tap()
        let limit = app.textFields["Monthly limit"]
        XCTAssertTrue(limit.waitForExistence(timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(limit.waitForNonExistence(timeout: 5))
        app.buttons["Delete Budget"].tap()
        app.sheets.buttons["Delete Budget"].firstMatch.exists ? app.sheets.buttons["Delete Budget"].firstMatch.tap() : app.buttons.matching(identifier: "Delete Budget").element(boundBy: 1).tap()
        XCTAssertTrue(app.navigationBars["Goals"].waitForExistence(timeout: 5))
        XCTAssertTrue(card("Food").waitForNonExistence(timeout: 5))
        XCTAssertTrue(card("Shopping").exists)
        shot("After deleting")
    }
}
