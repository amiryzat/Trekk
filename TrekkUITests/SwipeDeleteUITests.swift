import XCTest

/// A payment is deleted with a swipe to the left and the button behind it, and the keyboard of its form closes.
/// Run on a fresh simulator: it creates an account and transactions in the app's real store.
@MainActor
final class SwipeDeleteUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testASwipeAndDeleteRemoveOnlyThatPayment() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        let accounts = app.buttons["Accounts, Manage your accounts"]
        if !accounts.waitForExistence(timeout: 3) { app.tabBars.buttons["More"].tap() }  // the notification question took the first tap
        accounts.tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Test bank")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()

        for note in ["Test account", "Test home", "Test one", "Test two", "Test three"] {
            app.tabBars.buttons["Add"].tap()
            let amount = app.textFields["Amount in ringgit"]
            XCTAssertTrue(amount.waitForExistence(timeout: 5))
            amount.tap(); amount.typeText("5")
            let field = app.textFields["Note (optional)"]
            for _ in 0..<3 where !field.isHittable { app.swipeUp() }
            field.tap(); field.typeText(note)
            app.navigationBars.buttons["Save"].tap()
            XCTAssertTrue(amount.waitForNonExistence(timeout: 5))
        }
        func row(_ note: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label CONTAINS %@", note)).firstMatch }
        let delete = app.buttons["Delete"]

        // Home: only the row moves, not the card, and only its payment goes.
        for _ in 0..<4 where !row("Test home").isHittable || row("Test home").frame.maxY > app.tabBars.firstMatch.frame.minY - 80 { app.swipeUp(velocity: .slow) }
        let still = row("Test one").frame.minX
        row("Test home").swipeLeft()
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "Home")
        XCTAssertEqual(row("Test one").frame.minX, still, accuracy: 1)
        shot(app, "Home")
        delete.tap()
        XCTAssertTrue(row("Test home").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("Test one").exists)
        // The opened account.
        app.tabBars.buttons["More"].tap()
        if accounts.waitForExistence(timeout: 2) { accounts.tap() }  // or the page is still open
        sleep(1)
        app.buttons["Cards"].tap(); sleep(1)
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Test bank'")).firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        sleep(1)
        for _ in 0..<2 where !row("Test account").isHittable { app.swipeUp(velocity: .slow) }
        row("Test account").swipeLeft()
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "Account")
        shot(app, "Account")
        delete.tap()
        XCTAssertTrue(row("Test account").waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Home"].tap()

        for _ in 0..<4 where !app.buttons["View history"].isHittable { app.swipeUp(velocity: .slow) }
        app.buttons["View history"].tap()
        XCTAssertTrue(app.navigationBars["Transactions"].waitForExistence(timeout: 5))
        sleep(1)
        for _ in 0..<2 where !row("Test two").isHittable { app.swipeUp(velocity: .slow) }
        row("Test two").swipeLeft(velocity: .fast)
        XCTAssertTrue(delete.waitForExistence(timeout: 3), "Transactions")
        shot(app, "Transactions")
        XCTAssertTrue(row("Test two").exists, "a swipe alone must delete nothing")
        // A second row closes the first.
        row("Test three").swipeLeft()
        sleep(1)
        shot(app, "Second row")
        XCTAssertEqual(app.buttons.matching(identifier: "Delete").count, 1)
        delete.tap()
        XCTAssertTrue(row("Test three").waitForNonExistence(timeout: 5))
        XCTAssertTrue(row("Test two").exists)
        shot(app, "After")
        // A tap still opens it.
        row("Test two").tap()
        XCTAssertTrue(app.navigationBars["Edit transaction"].waitForExistence(timeout: 5))

        let merchant = app.textFields["Merchant (optional)"], note = app.textFields["Note (optional)"], keyboard = app.keyboards.firstMatch
        for _ in 0..<3 where !note.isHittable { app.swipeUp() }
        merchant.tap(); merchant.typeText("Shop")
        note.tap(); note.typeText(" more")  // from one field to the next it stays
        XCTAssertTrue(keyboard.exists); XCTAssertEqual(note.value as? String, "Test two more")
        app.buttons["Clear Note (optional)"].tap(); sleep(1)
        XCTAssertTrue(keyboard.exists, "clearing is part of typing"); note.typeText("New")
        XCTAssertEqual(note.value as? String, "New")
        app.staticTexts["Details"].tap()
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "a tap on the page")
        // A button works at the first tap, also while typing.
        app.swipeDown(); app.swipeDown(); sleep(1)  // under the title bar it counts as hittable
        app.textFields["Amount in ringgit"].tap()
        XCTAssertTrue(keyboard.waitForExistence(timeout: 3))
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category'")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Food"].firstMatch.waitForExistence(timeout: 3), "the page of categories")
        app.navigationBars["Category"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Edit transaction"].waitForExistence(timeout: 3))
        if !keyboard.waitForExistence(timeout: 2) { app.textFields["Amount in ringgit"].tap(); XCTAssertTrue(keyboard.waitForExistence(timeout: 3)) }
        let words = app.staticTexts["Paid from"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        words.press(forDuration: 0.05, thenDragTo: words.withOffset(CGVector(dx: 0, dy: 90)))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 3), "a drag down")
        app.swipeUp(); app.swipeUp(); sleep(1)
        shot(app, "Form end")
        XCTAssertEqual(app.buttons["Delete Transaction"].frame.minY, app.buttons["Save as Template"].frame.minY, accuracy: 1)
        app.buttons["Split this transaction"].tap()
        XCTAssertTrue(app.buttons["Split this transaction"].waitForNonExistence(timeout: 5) || app.navigationBars.count > 1)
    }
}
