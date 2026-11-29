import XCTest

/// テスト用のアプリに置いたキーボードを、実際にタップ・フリックして確かめる
final class KeyboardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(before: String = "", after: String = "", clipboard: String? = nil) {
        app.launchEnvironment["TEXT_BEFORE"] = before
        app.launchEnvironment["TEXT_AFTER"] = after
        if let clipboard {
            app.launchEnvironment["CLIPBOARD"] = clipboard
        }
        app.launch()
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 20))
    }

    /// 確定した文字が expected になるのを待つ（改行は ⏎、カーソルは |）
    private func waitForCommitted(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label == %@", "C:\(expected)")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("committed"))
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 5), .completed,
            "確定した文字が「\(expected)」にならない（実際: \(committed)）", file: file, line: line
        )
    }

    private func flickDelete(dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private var committed: String { String(element("committed").label.dropFirst(2)) }
    private var marked: String { String(element("marked").label.dropFirst(2)) }

    private func flick(_ key: String, dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element("flick-\(key)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    private func waitForMarked(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label == %@", "M:\(expected)")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("marked"))
        XCTAssertEqual(
            XCTWaiter.wait(for: [expectation], timeout: 5), .completed,
            "変換中の文字が「\(expected)」にならない（実際: \(marked)）", file: file, line: line
        )
    }

    func testTapTypesCenterCharacter() {
        launch()
        element("flick-あ").tap()
        waitForMarked("あ")
    }

    func testFlickTypesEachDirection() {
        launch()
        flick("あ", dx: -40)
        flick("あ", dy: -40)
        flick("あ", dx: 40)
        flick("あ", dy: 40)
        waitForMarked("いうえお")
    }

    /// 「あ」を下にフリックしたとき、下の「た」のキーの上で指を離しても「お」になる
    func testFlickDownOverTheKeyBelowStillTypesO() {
        launch()
        flick("あ", dy: 60)
        waitForMarked("お")
    }

    func testTappingCandidateCommits() {
        launch()
        element("flick-あ").tap()
        flick("あ", dx: -40)
        waitForMarked("あい")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        candidate.tap()
        let predicate = NSPredicate(format: "label == %@", "M:")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("marked"))
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "候補をタップしても確定しない")
        XCTAssertNotEqual(committed, "|")
    }

    /// 指が少し（6pt）すべっても、候補のタップとして確定する
    func testCandidateTapWithSmallDriftStillCommits() {
        launch()
        element("flick-あ").tap()
        waitForMarked("あ")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 6, dy: 3)))
        let predicate = NSPredicate(format: "label == %@", "M:")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("marked"))
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "少しすべったタップで確定しない")
        XCTAssertNotEqual(committed, "|")
    }

    func testConfirmKeyCommitsKana() {
        launch()
        element("flick-あ").tap()
        waitForMarked("あ")
        app.buttons["確定"].tap()
        waitForCommitted("あ|")
    }

    // MARK: - 行頭・行末までの削除

    func testDeleteFlickLeftDeletesToLineStart() {
        launch(before: "abc\ndef")
        flickDelete(dx: -70)
        waitForCommitted("abc⏎|")
    }

    func testDeleteFlickUpDeletesToLineEndThenTheNewline() {
        launch(before: "abc\nde", after: "f\nghi")
        flickDelete(dy: -70)
        waitForCommitted("abc⏎de|⏎ghi")
        // すでに行末なので、次は改行を 1 つ消す
        flickDelete(dy: -70)
        waitForCommitted("abc⏎de|ghi")
    }

    func testDeleteTapDeletesOneCharacter() {
        launch(before: "abc")
        element("delete").tap()
        waitForCommitted("ab|")
    }

    // MARK: - クリップボード

    func testClipboardButtonTypesClipboardText() {
        launch(before: "前", clipboard: "コピーした文字")
        let button = element("candidate-clipboard")
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        waitForCommitted("前コピーした文字|")
    }

    func testClipboardButtonIsHiddenWhileComposing() {
        launch(clipboard: "コピーした文字")
        XCTAssertTrue(element("candidate-clipboard").waitForExistence(timeout: 5))
        element("flick-あ").tap()
        waitForMarked("あ")
        XCTAssertFalse(element("candidate-clipboard").exists)
    }
}
