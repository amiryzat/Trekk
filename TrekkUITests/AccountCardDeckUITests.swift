import XCTest

/// Synthetic data only. Run on the dedicated Trekk UITest simulator.
@MainActor
final class AccountCardDeckUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testSwipeAndPeekCycleThroughCardsAndSeeAllOpensAccounts() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.welcomed", "YES"]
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
                if !app.buttons["Add account"].exists {
                    app.buttons["Accounts, Manage your accounts"].tap()
                }
            }
            app.buttons["Add account"].tap()
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap()
            field.typeText(name)
            app.buttons["Save"].tap()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))

            app.tabBars.buttons["Home"].tap()
            XCTAssertTrue(deck.waitForExistence(timeout: 5), app.debugDescription)
            assertVisibleCard(names[0], in: deck)
            guard index > 0 else { XCTAssertFalse(next.exists); continue }
            assertPage(1, of: index + 1, in: app)
            XCTAssertEqual(next.frame.minX, deck.frame.maxX, accuracy: 1)
            XCTAssertEqual(next.frame.midY, deck.frame.midY, accuracy: 1)
            XCTAssertEqual(next.frame.width, CGFloat(index) * 14, accuracy: 1)
            XCTAssertLessThan(next.frame.height, deck.frame.height)
        }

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
        assertPage(2, of: 3, in: app)

        let partialStart = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.5))
        let partialEnd = deck.coordinate(withNormalizedOffset: CGVector(dx: 0.52, dy: 0.5))
        partialStart.press(forDuration: 0.05, thenDragTo: partialEnd, withVelocity: .slow, thenHoldForDuration: 0.4)
        assertVisibleCard(names[1], in: deck)
        assertPage(2, of: 3, in: app)

        deck.swipeRight()
        assertVisibleCard(names[0], in: deck)
        assertPage(1, of: 3, in: app)

        deck.swipeLeft()
        deck.swipeLeft()
        assertVisibleCard(names[2], in: deck)
        assertPage(3, of: 3, in: app)

        deck.swipeLeft()
        assertVisibleCard(names[2], in: deck)

        let peek = next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        peek.tap()
        assertVisibleCard(names[0], in: deck)
        assertPage(1, of: 3, in: app)
        peek.tap()
        assertVisibleCard(names[1], in: deck)
        assertPage(2, of: 3, in: app)

        app.buttons["See All"].tap()
        XCTAssertTrue(app.navigationBars["Accounts"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts[names[2]].isHittable)
    }

    private func assertPage(_ page: Int, of count: Int, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let pager = app.descendants(matching: .any).matching(identifier: "Card").firstMatch
        XCTAssertEqual(pager.value as? String, "\(page) of \(count)", file: file, line: line)
    }

    private func assertVisibleCard(_ title: String, in deck: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(deck.label.contains(title), "Expected \(title), found \(deck.label)", file: file, line: line)
    }
}
