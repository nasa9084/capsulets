import XCTest

/// Whether the small-utilities edition of Capsulets (CapsuletsLite) launches and shows its first screen.
/// The app that launches is decided by this test's target (dependencies in project.yml), so no Bundle ID is written
final class CapsuletsLiteUITests: XCTestCase {
    func testLaunchShowsFortuneMeal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        // The last selected tab is remembered, so open Gohan Kuji first
        if app.tabBars.buttons["ごはんくじ"].waitForExistence(timeout: 30) {
            app.tabBars.buttons["ごはんくじ"].tap()
        }
        XCTAssertTrue(app.buttons["くじを引く"].waitForExistence(timeout: 30), "ごはんくじの画面が出ない")
        // There are two capsulets (Gohan Kuji and the clip notebook), so the tabs are shown
        XCTAssertTrue(app.tabBars.buttons["ごはんくじ"].exists, "ごはんくじのタブが出ない")
        XCTAssertTrue(app.tabBars.buttons["クリップ帳"].exists, "クリップ帳のタブが出ない")
        app.tabBars.buttons["クリップ帳"].tap()
        XCTAssertTrue(app.navigationBars["クリップ帳"].waitForExistence(timeout: 15), "クリップ帳の画面が出ない")
        // The keyboard and Ashiato are not included
        XCTAssertFalse(app.buttons["キーボード"].exists)
        XCTAssertFalse(app.buttons["足あと"].exists)
    }
}
