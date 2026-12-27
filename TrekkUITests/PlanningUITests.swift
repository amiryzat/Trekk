import XCTest

/// Opens every page added in build 76 from More and keeps a screenshot of each, and drags an account to the top.
@MainActor
final class PlanningUITests: XCTestCase {
    func testEveryPageOpensInDark() { openAll("Dark") }
    func testEveryPageOpensInLight() { openAll("Light") }

    func testTheAccountDraggedToTheTopIsTheFirstCardOnHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        func card(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name + ",")).firstMatch }
        let prefix = "Order " + String(UUID().uuidString.prefix(6))
        for name in [prefix + " A", prefix + " B"] {
            app.buttons["Add account"].firstMatch.tap()
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(name)
            app.buttons["Save"].tap()
            XCTAssertTrue(card(name).waitForExistence(timeout: 5))
        }
        // Hold B's card, then drag it above A's.
        let from = card(prefix + " B").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
        from.press(forDuration: 0.6, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 0.5)
        XCTAssertLessThan(card(prefix + " B").frame.minY, card(prefix + " A").frame.minY)
        shoot(app, "Accounts rearranged")
        app.terminate(); app.launch()
        let deck = app.descendants(matching: .any).matching(identifier: "active-account-card").firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue((deck.label + deck.debugDescription).contains(prefix + " B"), deck.debugDescription)
        shoot(app, "Home after rearranging")
    }

    func testEveryAddFormOpensAndCancels() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        app.tabBars.buttons["More"].tap()
        for page in ["Templates", "Money Plan", "Trips", "Reminders", "Who Owes Who", "Bill Split", "Net Worth"] {
            guard open(page, in: app) else { continue }
            let buttons = app.navigationBars[page].buttons
            buttons.element(boundBy: buttons.count - 1).tap()
            let cancel = app.buttons["Cancel"].firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 5), "\(page): no form")
            shoot(app, "Form \(page)")
            if cancel.exists { cancel.tap() }
            XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5))
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 5))
        }
    }

    private func open(_ page: String, in app: XCUIApplication) -> Bool {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", page + ",")).firstMatch
        for _ in 0..<8 where !(row.exists && row.isHittable && row.frame.maxY < app.frame.maxY - 110) { app.swipeUp(velocity: 600) }
        guard row.exists else { XCTFail("\(page) isn't in More"); return false }
        row.tap()
        XCTAssertTrue(app.navigationBars[page].waitForExistence(timeout: 5), "\(page) didn't open")
        return true
    }

    private func openAll(_ appearance: String) {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.appearance", appearance.lowercased()]
        app.launch()
        shoot(app, "\(appearance) Home")
        for tab in ["Statistics", "Goals"] { app.tabBars.buttons[tab].tap(); shoot(app, "\(appearance) \(tab)") }
        app.tabBars.buttons["More"].tap()
        for page in ["App Lock", "Transactions", "Templates", "Money Plan", "Trips", "Reminders", "Who Owes Who", "Bill Split", "Monthly Report", "Net Worth", "Statement Import"] {
            guard open(page, in: app) else { continue }
            shoot(app, "\(appearance) \(page)")
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["More"].waitForExistence(timeout: 5), "\(page) didn't go back")
        }
    }

    private func shoot(_ app: XCUIApplication, _ name: String) {
        _ = app.wait(for: .runningForeground, timeout: 1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
}
