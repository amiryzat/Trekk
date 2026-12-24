import XCTest

/// Synthetic data. Needs a fresh install on the dedicated Trekk UITest simulator.
@MainActor
final class AccountCardsUITests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws { continueAfterFailure = false }

    func testAnAccountFromLogoToDeletion() {
        app.launchArguments = ["-trekk.welcomed", "YES"]
        app.launch()

        // Without accounts Home shows only "Manage cards".
        let deck = app.descendants(matching: .any).matching(identifier: "active-account-card").firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue(deck.label.hasPrefix("Manage cards"), deck.label)
        deck.tap()

        // A logo fills in the name and the type of a new account.
        app.buttons["Add account"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New account"].waitForExistence(timeout: 5))
        row("Bank or e-wallet").tap()
        app.buttons["Maybank"].tap()
        XCTAssertEqual(app.textFields["Name"].value as? String, "Maybank")
        XCTAssertTrue(picker("Type").label.contains("Maybank") || picker("Type").value as? String == "Maybank", picker("Type").debugDescription)
        row("Card design").tap()
        app.buttons["Emerald"].tap()
        XCTAssertTrue(row("Card design").label.contains("Emerald"))
        shoot("New account")
        type(amount: "120")
        app.buttons["Save"].tap()
        XCTAssertTrue(card("Maybank").waitForExistence(timeout: 5))

        // A second one, split from the first.
        app.buttons["Add account"].firstMatch.tap()
        let name = app.textFields["Name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test Pocket")
        type(amount: "20")
        app.buttons["Split from another account"].tap()
        XCTAssertTrue(app.staticTexts["Take from"].exists)
        app.buttons["Save"].tap()
        XCTAssertTrue(card("Test Pocket").waitForExistence(timeout: 5))
        XCTAssertTrue(card("Maybank").label.contains("balance RM100.00"), card("Maybank").label)
        XCTAssertTrue(card("Test Pocket").label.contains("balance RM20.00"), card("Test Pocket").label)

        // Hide and show every amount.
        app.buttons["Hide balances"].firstMatch.tap()
        XCTAssertTrue(card("Maybank").label.contains("amounts hidden"))
        XCTAssertFalse(app.staticTexts["RM120.00"].exists)
        app.navigationBars["Accounts"].buttons.firstMatch.tap()
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue(deck.label.contains("amounts hidden"), deck.label)
        // The eye on the card, three times in one place: it doesn't move away, and never opens the card.
        let spot = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.48, dy: 0.5))
        for _ in 0..<3 { spot.tap() }
        XCTAssertTrue(deck.label.contains("balance RM100.00"), deck.label)
        shoot("Home")

        // The front card opens in the accounts screen, where its design changes. Another logo leaves the type alone.
        deck.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.15)).tap()
        XCTAssertTrue(app.buttons["Edit card"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Maybank → Test Pocket"].exists)
        shoot("Opened card")
        app.buttons["Edit card"].tap()
        XCTAssertTrue(app.navigationBars["Edit account"].waitForExistence(timeout: 5))
        row("Bank or e-wallet").tap()
        app.buttons["CIMB"].tap()
        XCTAssertTrue(picker("Type").label.contains("Maybank") || picker("Type").value as? String == "Maybank", picker("Type").debugDescription)
        row("Card design").tap()
        app.buttons["Midnight"].tap()
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["Edit account"].waitForNonExistence(timeout: 5))
        app.buttons["Edit card"].tap()
        XCTAssertTrue(row("Card design").waitForExistence(timeout: 5))
        XCTAssertTrue(row("Card design").label.contains("Midnight"))
        XCTAssertTrue(row("Bank or e-wallet").label.contains("CIMB"))
        app.buttons["Cancel"].tap()

        // Its transactions, and back to all cards with a drag.
        app.scrollViews.buttons["Transactions"].tap()
        XCTAssertTrue(app.buttons["Clear filters"].waitForExistence(timeout: 5))
        shoot("Transactions of a card")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["Edit card"].waitForExistence(timeout: 5))
        // A short pull lets it spring back, also from the eye. A longer one closes it.
        for spot in [CGVector(dx: 0.7, dy: 0.2), CGVector(dx: 0.45, dy: 0.5)] {
            let from = card("Maybank").coordinate(withNormalizedOffset: spot)
            from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: 40)), withVelocity: .slow, thenHoldForDuration: 0.4)
            XCTAssertTrue(app.buttons["Edit card"].isHittable)
            XCTAssertTrue(card("Maybank").label.contains("balance RM100.00"), card("Maybank").label)
        }
        let opened = card("Maybank").coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.2))
        opened.press(forDuration: 0.05, thenDragTo: opened.withOffset(CGVector(dx: 0, dy: 260)), withVelocity: 600, thenHoldForDuration: 0)
        XCTAssertTrue(app.buttons["Edit card"].waitForNonExistence(timeout: 5))

        // Hold the second card and drag it above the first.
        let below = card("Test Pocket").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        below.press(forDuration: 0.7, thenDragTo: below.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: 200, thenHoldForDuration: 0.4)
        XCTAssertLessThan(card("Test Pocket").frame.minY, card("Maybank").frame.minY)
        app.navigationBars["Accounts"].buttons.firstMatch.tap()
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue(deck.label.hasPrefix("Test Pocket"), deck.label)

        // Delete it, moving its transfer isn't possible to the account at the other end, so a third one takes it.
        app.buttons["See All"].tap()
        app.buttons["Add account"].firstMatch.tap()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Test Third")
        app.buttons["Save"].tap()
        XCTAssertTrue(card("Test Third").waitForExistence(timeout: 5))
        card("Test Pocket").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        app.scrollViews.buttons["More"].tap()
        app.buttons["Delete account"].tap()
        app.buttons["Move them to Test Third and delete"].tap()
        XCTAssertTrue(card("Test Pocket").waitForNonExistence(timeout: 5))
        XCTAssertTrue(card("Test Third").label.contains("balance RM20.00"), card("Test Third").label)

        // The list shows the same accounts, and stays chosen.
        app.segmentedControls.buttons["List"].tap()
        XCTAssertTrue(app.staticTexts["Test Third"].waitForExistence(timeout: 5))
        shoot("List")
        app.navigationBars["Accounts"].buttons.firstMatch.tap()
        app.buttons["See All"].tap()
        XCTAssertTrue(app.segmentedControls.buttons["List"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.segmentedControls.buttons["List"].isSelected)
    }

    private func row(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }
    private func picker(_ title: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch }

    /// In the accounts screen.
    private func card(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'wallet-card' AND label BEGINSWITH %@", name + ",")).firstMatch
    }

    private func type(amount: String) {
        let field = app.textFields["Amount in ringgit"]
        for _ in 0..<4 where !(field.exists && field.isHittable) { app.swipeUp(velocity: 400) }
        field.tap()
        field.typeText(amount)
    }

    private func shoot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
