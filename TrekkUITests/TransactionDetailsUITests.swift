import XCTest

/// A removed merchant stays removed, and merchants and notes used before can be picked again.
/// Run on a fresh simulator: it creates an account and transactions in the app's real store.
@MainActor
final class TransactionDetailsUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    func testRemovedMerchantStaysRemovedAndPastDetailsCanBePicked() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test bank")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForNonExistence(timeout: 5))
        app.tabBars.buttons["Home"].tap()

        let amount = app.textFields["Amount in ringgit"]
        let merchant = app.textFields["Merchant (optional)"]
        let note = app.textFields["Note (optional)"]

        // Something to pick later. The shop's name puts it in Food.
        app.tabBars.buttons["Add"].tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        for letter in "ab6c.5x0" { amount.typeText(String(letter)) }  // all at once is faster than the field can refuse them
        XCTAssertEqual(amount.value as? String, "6.50", "an amount must only take numbers")
        merchant.tap()
        merchant.typeText("Test Restaurant")
        note.tap()
        note.typeText("Synthetic drink")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))
        app.openTransactions()
        let both = app.staticTexts["Synthetic drink - Test Restaurant"]
        XCTAssertTrue(both.waitForExistence(timeout: 5))

        both.tap()
        XCTAssertTrue(app.buttons["Clear Merchant (optional)"].waitForExistence(timeout: 5))
        app.buttons["Clear Merchant (optional)"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Edit transaction"].waitForNonExistence(timeout: 5))
        let onlyNote = app.staticTexts["Synthetic drink"]
        XCTAssertTrue(onlyNote.waitForExistence(timeout: 5), "the row must show the note alone")
        shot(app, "row without merchant")
        onlyNote.tap()
        XCTAssertTrue(merchant.waitForExistence(timeout: 5))
        XCTAssertEqual(merchant.value as? String, "Merchant (optional)", "the merchant came back")
        merchant.tap()
        merchant.typeText("Test Restaurant")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Edit transaction"].waitForNonExistence(timeout: 5))

        // Pick both again: one from the empty field, one while typing.
        app.buttons["Add transaction"].tap()
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("7")
        merchant.tap()
        let pastMerchant = app.buttons["Test Restaurant"]
        XCTAssertTrue(pastMerchant.waitForExistence(timeout: 5))
        XCTAssertTrue(pastMerchant.isHittable, "the keyboard hides the suggestions")
        shot(app, "merchant suggestions")
        pastMerchant.tap()
        XCTAssertEqual(merchant.value as? String, "Test Restaurant")
        XCTAssertEqual(note.value as? String, "Note (optional)", "picking a merchant must not fill in the note")
        XCTAssertTrue(pastMerchant.waitForNonExistence(timeout: 5))
        note.tap()
        note.typeText("zz")
        XCTAssertFalse(app.buttons["Synthetic drink"].exists)
        app.buttons["Clear Note (optional)"].tap()
        note.typeText("dri")
        let pastNote = app.buttons["Synthetic drink"]
        XCTAssertTrue(pastNote.waitForExistence(timeout: 5))
        XCTAssertLessThanOrEqual(pastNote.frame.maxY, app.keyboards.firstMatch.frame.minY, "the keyboard hides the suggestions")
        XCTAssertLessThanOrEqual(note.frame.maxY, pastNote.frame.minY, "the suggestions hide the note")
        shot(app, "note suggestions")
        pastNote.tap()
        XCTAssertEqual(note.value as? String, "Synthetic drink")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["New transaction"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts.matching(identifier: "Synthetic drink - Test Restaurant").count, 2)
    }
}
