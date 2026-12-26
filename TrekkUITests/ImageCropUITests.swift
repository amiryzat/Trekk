import XCTest

/// Choosing, cropping and readjusting a subscription's logo. Needs a photo in the simulator's library.
@MainActor
final class ImageCropUITests: XCTestCase {
    private let app = XCUIApplication()
    override func setUp() async throws { continueAfterFailure = false }

    private func shot(_ name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot()); picture.name = name; picture.lifetime = .keepAlways; add(picture)
    }

    func testLogo() {
        app.launchArguments = ["-trekk.tests.home", "YES"]
        app.launch()
        app.tabBars.buttons["Goals"].tap(); app.buttons["Add Subscription"].firstMatch.tap()
        app.navigationBars["Add Subscription"].buttons["Back"].tap()  // what a run that broke off left behind
        app.buttons["Add Subscription"].firstMatch.tap()
        let name = app.textFields["e.g. Netflix, Spotify, Gym"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap(); name.typeText("Crop check\n")
        shot("form")
        app.buttons["Add logo"].tap()
        let photo = app.images["PXGGridLayout-Info"].firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 30)); sleep(1)
        photo.tap()

        let area = app.descendants(matching: .any)["crop-area"]
        XCTAssertTrue(area.waitForExistence(timeout: 10))
        XCTAssertEqual(area.value as? String, "100 percent")
        sleep(1); shot("crop")
        area.pinch(withScale: 2, velocity: 2)
        sleep(1); shot("zoomed")
        let zoom = area.value as? String
        XCTAssertNotEqual(zoom, "100 percent")
        area.swipeLeft(); sleep(1); shot("moved")
        app.buttons["Done"].tap()
        let edit = app.buttons["Edit logo"]
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Crop check")
        shot("cropped")

        // The whole picture is still there, as it was left. Cancel changes nothing.
        edit.tap(); app.buttons["Adjust"].tap()
        XCTAssertTrue(area.waitForExistence(timeout: 5))
        XCTAssertEqual(area.value as? String, zoom)
        area.doubleTap(); sleep(1)
        XCTAssertEqual(area.value as? String, "100 percent")
        app.buttons["Cancel"].tap()

        // The draft survives the crop page and the end of Trekk, and what was stored can still be adjusted.
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        app.terminate(); app.launch()
        app.tabBars.buttons["Goals"].tap(); app.buttons["Add Subscription"].firstMatch.tap()
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Crop check")
        edit.tap(); app.buttons["Adjust"].tap()
        XCTAssertTrue(area.waitForExistence(timeout: 5)); sleep(1); shot("stored")
        app.buttons["Cancel"].tap()
        edit.tap(); app.buttons["Remove"].tap()
        XCTAssertTrue(app.buttons["Add logo"].waitForExistence(timeout: 5))
        app.navigationBars["Add Subscription"].buttons["Back"].tap()
    }
}
