import XCTest

/// Whether the small-utilities edition of Capsulets (CapsuletsLite) launches and shows its first screen.
/// The app that launches is decided by this test's target (dependencies in project.yml), so no Bundle ID is written
final class CapsuletsLiteUITests: XCTestCase {
    func testLaunchShowsFortuneMeal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        // Tab items are not always exposed under app.tabBars (it depends on the iOS version), so look them up anywhere
        let fortuneMealTab = app.buttons["ごはんくじ"].firstMatch
        let clipsTab = app.buttons["クリップ帳"].firstMatch
        // There are two capsulets (Gohan Kuji and the clip notebook), so the tabs are shown
        if !fortuneMealTab.waitForExistence(timeout: 30) {
            print(app.debugDescription)
        }
        XCTAssertTrue(fortuneMealTab.exists, "ごはんくじのタブが出ない")
        XCTAssertTrue(clipsTab.exists, "クリップ帳のタブが出ない")
        // The last selected tab is remembered, so open Gohan Kuji first
        fortuneMealTab.tap()
        XCTAssertTrue(app.buttons["くじを引く"].waitForExistence(timeout: 30), "ごはんくじの画面が出ない")
        clipsTab.tap()
        XCTAssertTrue(app.navigationBars["クリップ帳"].waitForExistence(timeout: 15), "クリップ帳の画面が出ない")
        // The keyboard and Ashiato are not included
        XCTAssertFalse(app.buttons["キーボード"].exists)
        XCTAssertFalse(app.buttons["足あと"].exists)
    }
}
