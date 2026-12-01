import XCTest

/// Capsulets の小さな道具版（CapsuletsLite）が起動して、最初の画面が出るか。
/// 起動するアプリはこのテストのターゲット（project.yml の dependencies）で決まるので、Bundle ID は書かない
final class CapsuletsLiteUITests: XCTestCase {
    func testLaunchShowsFortuneMeal() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["くじを引く"].waitForExistence(timeout: 30), "ごはんくじの画面が出ない")
        // capsulet が 1 つだけなので、タブは出さない
        XCTAssertEqual(app.tabBars.count, 0, "タブが出ている")
        // キーボードと足あとは入っていない
        XCTAssertFalse(app.buttons["キーボード"].exists)
        XCTAssertFalse(app.buttons["足あと"].exists)
    }
}
