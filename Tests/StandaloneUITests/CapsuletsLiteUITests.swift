import XCTest

/// Whether the small-utilities edition of Capsulets (CapsuletsLite) launches and shows its first screen.
/// The app that launches is decided by this test's target (dependencies in project.yml), so no Bundle ID is written
final class CapsuletsLiteUITests: XCTestCase {
    func testLaunchShowsFortuneMeal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["くじを引く"].waitForExistence(timeout: 30), "ごはんくじの画面が出ない")
        // There is only one capsulet, so no tabs are shown
        XCTAssertEqual(app.tabBars.count, 0, "タブが出ている")
        // The keyboard and Ashiato are not included
        XCTAssertFalse(app.buttons["キーボード"].exists)
        XCTAssertFalse(app.buttons["足あと"].exists)
    }
}
