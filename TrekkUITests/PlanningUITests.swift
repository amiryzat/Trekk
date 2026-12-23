import XCTest

/// Opens every page added in build 76 from More and keeps a screenshot of each, and drags an account to the top.
@MainActor
final class PlanningUITests: XCTestCase {
    func testEveryPageOpensInDark() { openAll("Dark") }
    func testEveryPageOpensInLight() { openAll("Light") }

    func testTheAccountDraggedToTheTopIsTheFirstCardOnHome() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.welcomed", "YES"]
        app.launch()
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) { allow.tap() }
        app.tabBars.buttons["More"].tap()
        app.buttons["Accounts, Manage your accounts"].tap()
        let prefix = "Order " + String(UUID().uuidString.prefix(6))
        for name in [prefix + " A", prefix + " B"] {
            app.buttons["Add account"].tap()
            let field = app.textFields["Name"]
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.tap(); field.typeText(name)
            app.buttons["Save"].tap()
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 5))
        }
        app.buttons["Edit"].tap()
        let handles = app.images.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).allElementsBoundByIndex
            + app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder'")).allElementsBoundByIndex
        let moving = app.staticTexts[prefix + " B"].frame.midY
        guard let from = handles.min(by: { abs($0.frame.midY - moving) < abs($1.frame.midY - moving) }),
              let top = handles.min(by: { $0.frame.midY < $1.frame.midY }) else { return XCTFail(app.debugDescription) }
        from.press(forDuration: 0.6, thenDragTo: top, withVelocity: .slow, thenHoldForDuration: 0.5)
        shoot(app, "Accounts rearranged")
        app.buttons["Done"].tap()
        app.terminate(); app.launch()
        let deck = app.descendants(matching: .any).matching(identifier: "active-account-card").firstMatch
        XCTAssertTrue(deck.waitForExistence(timeout: 5))
        XCTAssertTrue((deck.label + deck.debugDescription).contains(prefix + " B"), deck.debugDescription)
        shoot(app, "Home after rearranging")
    }

    func testEveryAddFormOpensAndCancels() {
        continueAfterFailure = true
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.welcomed", "YES"]
        app.launch()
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
        app.launchArguments = ["-trekk.welcomed", "YES", "-trekk.appearance", appearance.lowercased()]
        app.launch()
        shoot(app, "\(appearance) Home")
        for tab in ["Transactions", "Goals"] { app.tabBars.buttons[tab].tap(); shoot(app, "\(appearance) \(tab)") }
        app.tabBars.buttons["More"].tap()
        for page in ["Templates", "Statement Import", "Item Prices", "Money Plan", "Trips", "Reminders", "Who Owes Who", "Bill Split", "Reports", "Monthly Report", "Net Worth", "App Lock"] {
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
