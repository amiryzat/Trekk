import XCTest

/// Synthetic data only. Run on the dedicated Trekk UITest simulator.
@MainActor
final class AccountCardDeckUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testSwipeAndPeekMoveThroughCardsAndSeeAllOpensAccounts() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()

        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        let prefix = "Deck " + String(UUID().uuidString.prefix(6))
        let names = [prefix + " A", prefix + " B", prefix + " C"]
        let deck = app.descendants(matching: .any).matching(identifier: "active-account-card").firstMatch
        let next = app.buttons["Next account card"]

        for (index, name) in names.enumerated() {
            if index > 0 {
                app.tabBars.buttons["More"].tap()
                if !app.buttons["Add account"].firstMatch.exists {
                    app.buttons["Accounts, Manage your accounts"].tap()
                }
            }
            app.buttons["Add account"].firstMatch.tap()
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(name)
            app.buttons["Save"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch.waitForExistence(timeout: 5))

            app.tabBars.buttons["Home"].tap()
            XCTAssertTrue(deck.waitForExistence(timeout: 5), app.debugDescription)
            assertVisibleCard(names[0], in: deck)
            // "Manage cards" is one more page after the accounts.
            assertPage(1, of: index + 2, in: app)
            XCTAssertEqual(next.frame.minX, deck.frame.maxX, accuracy: 1)
            XCTAssertEqual(next.frame.midY, deck.frame.midY, accuracy: 1)
            XCTAssertEqual(next.frame.width, CGFloat(min(index + 1, 2)) * 14, accuracy: 1)
            XCTAssertLessThan(next.frame.height, deck.frame.height)

            // The plus and back, past every card in between. Only the card in front may ever answer.
            dot(index + 1, of: index + 2, from: 0, in: app).tap()
            assertVisibleCard("Manage cards", in: deck)
            assertPage(index + 2, of: index + 2, in: app)
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "active-account-card").count, 1)
            dot(0, of: index + 2, from: index + 1, in: app).tap()
            assertVisibleCard(names[0], in: deck)
            assertPage(1, of: index + 2, in: app)
        }

        // A finger that slides along the dots.
        dot(0, of: 4, from: 0, in: app).press(forDuration: 0.05, thenDragTo: dot(2, of: 4, from: 0, in: app), withVelocity: .slow, thenHoldForDuration: 0.2)
        assertVisibleCard(names[2], in: deck)
        assertPage(3, of: 4, in: app)
        dot(2, of: 4, from: 2, in: app).press(forDuration: 0.05, thenDragTo: dot(0, of: 4, from: 2, in: app), withVelocity: .fast, thenHoldForDuration: 0.2)
        assertVisibleCard(names[0], in: deck)
        assertPage(1, of: 4, in: app)

        let preview = XCTAttachment(screenshot: app.screenshot())
        preview.name = "Two card edges on the right"
        preview.lifetime = .keepAlways
        add(preview)

        deck.swipeRight()
        assertVisibleCard(names[0], in: deck)

        let start = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))
        let end = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
        assertVisibleCard(names[1], in: deck)
        assertPage(2, of: 4, in: app)

        let partialStart = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        let partialEnd = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.5))
        partialStart.press(forDuration: 0.05, thenDragTo: partialEnd, withVelocity: .slow, thenHoldForDuration: 0.4)
        assertVisibleCard(names[1], in: deck)
        assertPage(2, of: 4, in: app)

        // The same from the eye: a short drag is not a tap on it either.
        let eye = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.5))
        eye.press(forDuration: 0.05, thenDragTo: eye.withOffset(CGVector(dx: -40, dy: 0)), withVelocity: .slow, thenHoldForDuration: 0.4)
        XCTAssertTrue(deck.label.contains("balance RM0.00"), deck.label)
        eye.tap()
        XCTAssertTrue(deck.label.contains("amounts hidden"), deck.label)
        eye.tap()

        deck.swipeRight()
        assertVisibleCard(names[0], in: deck)
        assertPage(1, of: 4, in: app)

        deck.swipeLeft()
        deck.swipeLeft()
        assertVisibleCard(names[2], in: deck)
        assertPage(3, of: 4, in: app)
        // Only "Manage cards" is left behind the last account.
        XCTAssertEqual(next.frame.minX, deck.frame.maxX, accuracy: 1)
        XCTAssertEqual(next.frame.width, 14, accuracy: 1)

        deck.swipeLeft()
        assertVisibleCard("Manage cards", in: deck)
        assertPage(4, of: 4, in: app)
        deck.swipeLeft()
        assertVisibleCard("Manage cards", in: deck)
        assertPage(4, of: 4, in: app)

        // Nothing comes after it, so there is no edge to tap.
        XCTAssertFalse(next.exists)

        // Back to the first card with its dot.
        let pager = app.descendants(matching: .any).matching(identifier: "Card").firstMatch
        XCTAssertGreaterThanOrEqual(pager.frame.height, 43.9)
        XCTAssertGreaterThanOrEqual(pager.frame.minY, deck.frame.maxY - 1)
        pager.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 17, dy: 0)).tap()
        assertVisibleCard(names[0], in: deck)
        assertPage(1, of: 4, in: app)
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        assertVisibleCard(names[1], in: deck)
        assertPage(2, of: 4, in: app)

        app.buttons["See All"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", names[2] + ",")).firstMatch.isHittable)
    }

    /// The middle of a dot, or of the plus, while `current` is the wide one.
    private func dot(_ page: Int, of count: Int, from current: Int, in app: XCUIApplication) -> XCUICoordinate {
        let pager = app.descendants(matching: .any).matching(identifier: "Card").firstMatch
        let wide: CGFloat = page > current ? 12 : page == current && page < count - 1 ? 6 : 0
        return pager.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 14 + CGFloat(page) * 13 + wide + (page == count - 1 ? 6.5 : 3), dy: 0))
    }

    private func assertPage(_ page: Int, of count: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let pager = app.descendants(matching: .any).matching(identifier: "Card").firstMatch
        XCTAssertEqual(pager.value as? String, "\(page) of \(count)", file: file, line: line)
    }

    private func assertVisibleCard(_ title: String, in deck: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(deck.label.contains(title), "Expected \(title), found \(deck.label)", file: file, line: line)
    }
}
