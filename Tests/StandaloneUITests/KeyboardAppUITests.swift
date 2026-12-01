import XCTest

/// キーボードのアプリ（KeyboardApp）が起動して、設定の画面が出るか（キーボード拡張機能そのものは動かさない）
final class KeyboardAppUITests: XCTestCase {
    func testLaunchShowsKeyboardSettings() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.navigationBars["キーボード"].waitForExistence(timeout: 30), "キーボードの画面が出ない")
        XCTAssertTrue(app.buttons["定型文"].exists, "定型文の入口がない")
        XCTAssertTrue(app.buttons["キーボードのログ"].exists, "ログの入口がない")
    }
}
