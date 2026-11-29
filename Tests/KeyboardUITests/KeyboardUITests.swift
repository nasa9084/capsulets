import XCTest

/// テスト用のアプリに置いたキーボードを、実際にタップ・フリックして確かめる
final class KeyboardUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launch()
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
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        element("flick-あ").tap()
        waitForMarked("あ")
    }

    func testFlickTypesEachDirection() {
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        flick("あ", dx: -40)
        flick("あ", dy: -40)
        flick("あ", dx: 40)
        flick("あ", dy: 40)
        waitForMarked("いうえお")
    }

    /// 「あ」を下にフリックしたとき、下の「た」のキーの上で指を離しても「お」になる
    func testFlickDownOverTheKeyBelowStillTypesO() {
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        flick("あ", dy: 60)
        waitForMarked("お")
    }

    func testTappingCandidateCommits() {
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        element("flick-あ").tap()
        flick("あ", dx: -40)
        waitForMarked("あい")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        candidate.tap()
        let predicate = NSPredicate(format: "label == %@", "M:")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("marked"))
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "候補をタップしても確定しない")
        XCTAssertFalse(committed.isEmpty)
    }

    /// 指が少し（6pt）すべっても、候補のタップとして確定する
    func testCandidateTapWithSmallDriftStillCommits() {
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        element("flick-あ").tap()
        waitForMarked("あ")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 5))
        let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 6, dy: 3)))
        let predicate = NSPredicate(format: "label == %@", "M:")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("marked"))
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "少しすべったタップで確定しない")
        XCTAssertFalse(committed.isEmpty)
    }

    func testConfirmKeyCommitsKana() {
        XCTAssertTrue(element("flick-あ").waitForExistence(timeout: 10))
        element("flick-あ").tap()
        waitForMarked("あ")
        app.buttons["確定"].tap()
        let predicate = NSPredicate(format: "label == %@", "C:あ")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element("committed"))
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 5), .completed, "確定キーで確定しない（実際: \(committed)）")
    }
}
