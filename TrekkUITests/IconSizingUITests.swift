import XCTest

@MainActor
final class IconSizingUITests: XCTestCase {
    func testSelectedAndUnselectedTabsAtDifferentTextSizes() {
        let app = XCUIApplication()
        for (appearance, textSize) in [("dark", "UICTContentSizeCategoryS"), ("light", "UICTContentSizeCategoryAccessibilityXXXL")] {
            app.launchArguments = ["-trekk.tests.home", "YES", "-trekk.appearance", appearance,
                                   "-UIPreferredContentSizeCategoryName", textSize]
            app.launch()
            let tabs = app.tabBars
            XCTAssertTrue(tabs.buttons["Home"].waitForExistence(timeout: 8))
            tabs.buttons["More"].tap()
            XCTAssertTrue(tabs.buttons["More"].isSelected)
            XCTAssertFalse(tabs.buttons["Home"].isSelected)
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "Navigation \(appearance)"
            picture.lifetime = .keepAlways
            add(picture)
            app.terminate()
        }
    }
}
