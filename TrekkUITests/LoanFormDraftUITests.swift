import XCTest

/// Synthetic data only. Leaving the app with the Loans & BNPL sheet open must not lose what was typed.
@MainActor
final class LoanFormDraftUITests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testTypedPlanSurvivesLeavingTheApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        openDebt(app)
        openSheet(app)
        let amount = app.textFields.firstMatch
        amount.tap()
        amount.typeText("250")
        let name = app.textFields["e.g. Atome, iPhone 15"]
        name.tap()
        name.typeText("Draft check")

        XCUIDevice.shared.press(.home)
        sleep(3)
        app.activate()

        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5), "sheet closed after returning")
        XCTAssertEqual(app.textFields["e.g. Atome, iPhone 15"].value as? String, "Draft check")

        // Even if iOS ends the app, reopening the sheet brings the draft back.
        app.terminate()
        app.launch()
        openDebt(app)
        openSheet(app)
        XCTAssertEqual(app.textFields["e.g. Atome, iPhone 15"].value as? String, "Draft check")

        // Cancel throws the draft away.
        app.navigationBars["Loans & BNPL"].buttons["Cancel"].tap()
        openSheet(app)
        XCTAssertNotEqual(app.textFields["e.g. Atome, iPhone 15"].value as? String, "Draft check")
        app.navigationBars["Loans & BNPL"].buttons["Cancel"].tap()
    }

    /// Loans are in the Debt half of Bills & Debt.
    private func openDebt(_ app: XCUIApplication) {
        app.tabBars.buttons["Home"].tap()
        let card = app.buttons["open-bills"]
        for _ in 0..<4 where !card.isHittable { app.swipeUp() }
        card.tap()
        app.segmentedControls.buttons["Debt"].tap()
        XCTAssertTrue(app.staticTexts["PayLater debt"].waitForExistence(timeout: 5))
    }

    private func openSheet(_ app: XCUIApplication) {
        let add = app.buttons["Add loan or PayLater plan"]
        for _ in 0..<8 where !add.isHittable { app.swipeUp() }
        add.tap()
        app.buttons["Loan or instalment (BNPL)"].tap()
        XCTAssertTrue(app.navigationBars["Loans & BNPL"].waitForExistence(timeout: 5))
    }
}
