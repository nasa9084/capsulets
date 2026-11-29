import XCTest

/// テスト用のアプリに置いたキーボードを、実際にタップ・フリックして確かめるテストの土台
class KeyboardUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// 起動する。settings はテスト用アプリの TestSettings に渡す環境変数（LAYOUT, SNIPPETS など）
    func launch(
        before: String = "", after: String = "", clipboard: String? = nil,
        settings: [String: String] = [:], waitFor key: String = "flick-あ"
    ) {
        app.launchEnvironment["TEXT_BEFORE"] = before
        app.launchEnvironment["TEXT_AFTER"] = after
        if let clipboard {
            app.launchEnvironment["CLIPBOARD"] = clipboard
        }
        for (name, value) in settings {
            app.launchEnvironment[name] = value
        }
        app.launch()
        XCTAssertTrue(element(key).waitForExistence(timeout: 20), "キーボードが出ない（\(key)）")
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    var committed: String { String(element("committed").label.dropFirst(2)) }
    var marked: String { String(element("marked").label.dropFirst(2)) }

    /// 表示が条件を満たすまで待つ
    func wait(
        for element: XCUIElement, _ format: String, _ arguments: CVarArg..., timeout: TimeInterval = 5
    ) -> Bool {
        let predicate = NSPredicate(format: format, argumentArray: arguments)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter.wait(for: [expectation], timeout: timeout) == .completed
    }

    /// 確定した文字が expected になるのを待つ（改行は ⏎、カーソルは |）
    func waitForCommitted(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            wait(for: element("committed"), "label == %@", "C:\(expected)"),
            "確定した文字が「\(expected)」にならない（実際: \(committed)）", file: file, line: line
        )
    }

    func waitForMarked(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            wait(for: element("marked"), "label == %@", "M:\(expected)"),
            "変換中の文字が「\(expected)」にならない（実際: \(marked)）", file: file, line: line
        )
    }

    func waitForExistence(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element(identifier).waitForExistence(timeout: 5), "\(identifier) が出ない", file: file, line: line)
    }

    /// キーを押して、指定の方向へすばやく動かして離す
    func flick(_ identifier: String, dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element(identifier).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
    }

    /// 削除キーのフリック。長押しの連続削除（0.4 秒後）が始まらないよう、速く動かす
    func flickDelete(dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element("delete").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)),
            withVelocity: 1000, thenHoldForDuration: 0.05
        )
    }

    func tapKey(_ center: String) {
        element("flick-\(center)").tap()
    }

    /// かなをタップとフリックで打つ（テストで使う文字だけ）
    func typeKana(_ text: String) {
        let keys: [Character: (String, CGFloat, CGFloat)] = [
            "あ": ("あ", 0, 0), "い": ("あ", -40, 0), "う": ("あ", 0, -40),
            "か": ("か", 0, 0), "き": ("か", -40, 0), "さ": ("さ", 0, 0), "し": ("さ", -40, 0),
            "た": ("た", 0, 0), "は": ("は", 0, 0), "ん": ("わ", 0, -40),
        ]
        for character in text {
            guard let (key, dx, dy) = keys[character] else { return XCTFail("\(character) の打ち方がない") }
            if dx == 0, dy == 0 {
                tapKey(key)
            } else {
                flick("flick-\(key)", dx: dx, dy: dy)
            }
        }
    }

    /// 候補の欄から、絵文字で始まる候補（「🤔 thinking」など）をタップする
    func tapEmojiCandidate(_ emoji: String, file: StaticString = #filePath, line: UInt = #line) {
        let candidate = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-' AND label BEGINSWITH %@", emoji))
            .firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 5), "\(emoji) が候補に出ない", file: file, line: line)
        candidate.tap()
    }

    /// 「かんじ」を打つ（候補が多く、変換の範囲を変えられる長さ）
    func typeKanji() {
        typeKana("かんし")
        app.buttons["゛゜小"].tap()
        waitForMarked("かんじ")
    }
}
