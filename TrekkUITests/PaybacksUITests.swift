import XCTest

/// Synthetic data only. Needs a fresh install on the Trekk UITest simulator.
@MainActor final class PaybacksUITests: XCTestCase {
    private func shoot(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }

    /// From the Home card: a friend paid, is paid back, and gets another name.
    func testAFriendPaysAndIsPaidBack() { run("dark") }
    func testAFriendPaysAndIsPaidBackInLight() { run("light") }

    private func run(_ look: String) {
        continueAfterFailure = false
        let name = "Friend \(UUID().uuidString.prefix(4))"
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.appearance", look]
        app.launch()
        let card = app.buttons["open-paybacks"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        for _ in 0..<4 where !card.isHittable { app.swipeUp(velocity: 400) }
        shoot(app, "\(look) Home")
        card.tap()
        let page = app.navigationBars["Paybacks"]
        XCTAssertTrue(page.waitForExistence(timeout: 5))
        shoot(app, "\(look) Paybacks before")
        page.buttons["Add"].tap()
        XCTAssertTrue(app.navigationBars["New payback"].waitForExistence(timeout: 5))
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Enter an amount."].waitForExistence(timeout: 3))
        app.textFields["Amount in ringgit"].firstMatch.tap()
        app.typeText("20")
        app.textFields["Name"].firstMatch.tap()
        app.typeText(name + "\n")
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 3), "the name became a chip")
        app.buttons["Split equally"].firstMatch.tap()
        // A row reads as one: the name and its amount.
        XCTAssertTrue(app.staticTexts["\(name), RM10.00"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.staticTexts["You, RM10.00"].exists, "the user's own part")
        shoot(app, "\(look) I paid")
        app.buttons["Loan"].firstMatch.tap()
        XCTAssertTrue(app.buttons["I borrowed"].firstMatch.waitForExistence(timeout: 3))
        shoot(app, "\(look) Loan")
        app.buttons["They paid"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["YOUR SHARE"].waitForExistence(timeout: 3))
        app.buttons["Save"].firstMatch.tap()

        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        XCTAssertTrue(row.label.contains("you owe"), row.label)
        shoot(app, "\(look) Paybacks after")
        row.tap()
        XCTAssertTrue(app.staticTexts["You owe"].waitForExistence(timeout: 5))
        shoot(app, "\(look) Person")
        app.buttons["Paid back"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Settled"].waitForExistence(timeout: 5), "the whole amount is filled in")
        shoot(app, "\(look) Paid back")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["All settled"].waitForExistence(timeout: 5))
        shoot(app, "\(look) Person settled")

        // Swiped away, it is owed again.
        let paid = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'You paid them back'")).firstMatch
        XCTAssertTrue(paid.waitForExistence(timeout: 3))
        paid.swipeLeft()
        // Its trash icon is read too: "trash, Delete".
        let delete = app.buttons.matching(NSPredicate(format: "label ENDSWITH 'Delete'")).firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 3))
        shoot(app, "\(look) Swiped")
        delete.tap()
        XCTAssertTrue(app.staticTexts["You owe"].waitForExistence(timeout: 5))
        XCTAssertTrue(paid.waitForNonExistence(timeout: 3))

        app.buttons["Options"].firstMatch.tap()
        app.buttons["Rename"].firstMatch.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.typeText(" B")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars[name + " B"].waitForExistence(timeout: 5))
    }
}
