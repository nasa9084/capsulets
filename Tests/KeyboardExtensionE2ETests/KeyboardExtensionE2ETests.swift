import XCTest

/// Tests that use the real keyboard extension (CapsuletsKeyboard) in Capsulets' test-typing field.
/// The keyboard must be enabled in the simulator settings (extension-e2e in .github/scripts/run-tests.sh).
/// Full Access stays off (the default).
///
/// Whether the extension's keys are visible to the test (obtainable through accessibility) depends on the environment,
/// so log what is visible first, then operate using what is visible
class KeyboardExtensionE2ETestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        // Typing again at each position, so allow longer than the default (180 seconds)
        executionTimeAllowance = 900
        app = XCUIApplication()
        app.launch()
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    var textView: XCUIElement { app.textViews.firstMatch }
    var text: String { (textView.value as? String) ?? "" }

    func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Log the visible elements that seem related to the keyboard (to check how much is visible)
    func logKeyboardElements(_ when: String) {
        let lines = app.debugDescription.split(separator: "\n")
            .filter { $0.contains("flick-") || $0.contains("candidate-") || $0.contains("Keyboard") || $0.contains("keyboard") }
        print("E2E[\(when)] 見えたキーボードの要素 \(lines.count) 行:")
        for line in lines.prefix(80) {
            print("E2E   \(line)")
        }
        print("E2E[\(when)] app.keyboards.count=\(app.keyboards.count) flick-あ.exists=\(element("flick-あ").exists) window=\(app.windows.firstMatch.frame)")
        if app.keyboards.count > 0 {
            print("E2E[\(when)] キーボードの中身:\n" + app.keyboards.firstMatch.debugDescription.split(separator: "\n").prefix(60).map { "E2E   \($0)" }.joined(separator: "\n"))
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let globe = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'keyboard'")).count
        print("E2E[\(when)] SpringBoard の keyboard を含む要素: \(globe)")
    }

    /// Open the "Keyboard" tab's test-typing field and wait for the Capsulets keyboard to appear.
    ///
    /// If the extension does not start in time, iOS shows the standard keyboard of the same language (Japanese kana) instead
    /// (this happened on CI right after restarting the simulator, and after a test that used the emoji list).
    /// The standard keyboard has no visible globe, so we cannot switch. In that case, relaunch the test-typing app and bring it up again
    func openOurKeyboard(file: StaticString = #filePath, line: UInt = #line) -> Bool {
        for attempt in 0..<3 {
            if attempt > 0 {
                print("E2E[開き直し \(attempt)] 試し打ちのアプリを起動し直す")
                app.terminate()
                app.launch()
            }
            guard focusTextView(file: file, line: line) else { continue }
            // The first time, starting the extension (including preparing the conversion engine) can take a while, so wait longer
            if element("flick-あ").waitForExistence(timeout: attempt == 0 ? 60 : 45) {
                return true
            }
            // If the previous test ended in QWERTY (the layout is remembered), return to flick with the globe
            if element("key-q").exists, element("globe").exists {
                element("globe").tap()
                if element("flick-あ").waitForExistence(timeout: 10) { return true }
            }
            logKeyboardElements("開き直し \(attempt) の前")
            attachScreen("keyboard-\(attempt)")
            let systemKeyboard = app.descendants(matching: .any).matching(identifier: "UIKeyboardLayoutStar Preview").firstMatch
            print("E2E[開き直し \(attempt)] 標準のキーボードが出ている: \(systemKeyboard.exists)")
        }
        logKeyboardElements("見つからない")
        attachScreen("no-keyboard")
        XCTFail("Capsulets のキーボードのキー（flick-あ）が見えない", file: file, line: line)
        return false
    }

    /// Open the "Keyboard" tab and select the test-typing field
    func focusTextView(file: StaticString, line: UInt) -> Bool {
        // The element type of the tab changes with the iOS version, so find it by name
        let tab = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "キーボード", XCUIElement.ElementType.navigationBar.rawValue))
            .firstMatch
        guard tab.waitForExistence(timeout: 30) else {
            print("E2E[タブなし]\n" + app.debugDescription.split(separator: "\n").prefix(120).joined(separator: "\n"))
            attachScreen("no-tab")
            return false
        }
        tab.tap()
        guard textView.waitForExistence(timeout: 15) else { return false }
        textView.tap()
        return true
    }


    func clear() {
        let button = app.buttons["消去"]
        if button.exists, button.isEnabled {
            button.tap()
        }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '' OR value == nil"), object: textView)], timeout: 5)
    }

    func flick(_ key: String, dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element("flick-\(key)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        if dx == 0, dy == 0 {
            start.tap()
        } else {
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
        }
    }

    /// When the CI machine is busy, the extension's response can be delayed 10 seconds or more (typed text appeared in the field after more than 10 seconds)
    func waitForText(_ predicate: String, _ argument: String, timeout: TimeInterval = 30) -> Bool {
        XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate, argument), object: textView)],
            timeout: timeout
        ) == .completed
    }

    /// Type a reading. Returns whether it could be typed (the reading appeared in the field)
    func type(_ reading: [(String, CGFloat, CGFloat)], expect: String) -> Bool {
        for (key, dx, dy) in reading {
            flick(key, dx: dx, dy: dy)
        }
        return waitForText("value == %@", expect, timeout: 30)
    }

    func candidate(where match: (String) -> Bool) -> XCUIElement? {
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-'"))
        for index in 0..<min(cells.count, 12) {
            let cell = cells.element(boundBy: index)
            if cell.exists, match(cell.label) { return cell }
        }
        return nil
    }

    /// A position inside the cell (point: pt from the cell's top-left)
    struct Spot {
        let name: String
        let point: (CGRect) -> CGVector
    }

    /// frame is the candidate's frame returned by accessibility (only the size of the text). The product's cell has 12pt of margin on each side,
    /// and its height fills the strip (34pt). Press both inside the text frame (including parts with no ink) and in the margins
    let spots: [Spot] = [
        Spot(name: "中央（文字の上）") { CGVector(dx: $0.width / 2, dy: $0.height / 2) },
        Spot(name: "文字の枠の左上の角") { _ in CGVector(dx: 3, dy: 3) },
        Spot(name: "文字の枠の右上の角") { CGVector(dx: $0.width - 3, dy: 3) },
        Spot(name: "文字の枠の左下の角") { CGVector(dx: 3, dy: $0.height - 3) },
        Spot(name: "文字の枠の右下の角") { CGVector(dx: $0.width - 3, dy: $0.height - 3) },
        Spot(name: "左の余白") { CGVector(dx: -8, dy: $0.height / 2) },
        Spot(name: "右の余白") { CGVector(dx: $0.width + 8, dy: $0.height / 2) },
        Spot(name: "上の端（欄の中）") { CGVector(dx: $0.width / 2, dy: $0.height / 2 - 14) },
        Spot(name: "下の端（欄の中）") { CGVector(dx: $0.width / 2, dy: $0.height / 2 + 14) },
    ]

    /// Type a reading, choose one candidate, tap various positions in the cell, and check that each one commits
    func checkCandidateSpots(
        reading: [(String, CGFloat, CGFloat)], kana: String, kind: String, match: @escaping (String) -> Bool
    ) {
        var results: [String] = []
        for spot in spots {
            clear()
            guard type(reading, expect: kana) else {
                XCTFail("[\(kind)] 読み「\(kana)」が打てない（欄: \(text)）")
                return
            }
            guard let cell = candidate(where: match) else {
                logKeyboardElements("候補なし")
                XCTFail("[\(kind)] 「\(kana)」の候補が見つからない")
                return
            }
            let label = cell.label
            let frame = cell.frame
            let offset = spot.point(frame)
            app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: frame.minX + offset.dx, dy: frame.minY + offset.dy))
                .tap()
            let committed = waitForText("value != %@", kana, timeout: 8)
            results.append("\(spot.name): \(committed ? "確定" : "反応なし")（候補 \(label)、セル \(frame)、欄 \(text)）")
            XCTAssertTrue(committed, "[\(kind)] 候補「\(label)」の\(spot.name)をタップしても確定しない（セル \(frame)）")
        }
        print("E2E[\(kind)] 結果:\n" + results.map { "E2E   " + $0 }.joined(separator: "\n"))
    }


    // MARK: - Other parts near the top of the keyboard

    /// Press at screen coordinates
    func tap(at point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    /// The upper half (1/4 of the height) and lower half (3/4) of an element
    func point(in frame: CGRect, _ fraction: CGFloat, x: CGFloat? = nil) -> CGPoint {
        CGPoint(x: x ?? frame.midX, y: frame.minY + frame.height * fraction)
    }

    func waitFor(_ element: XCUIElement, exists: Bool, timeout: TimeInterval = 8) -> Bool {
        XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == %@", NSNumber(value: exists)), object: element)],
            timeout: timeout
        ) == .completed
    }

    /// Remember the results one line at a time and log them together at the end. Anything that did not respond is made a failure (it is a real defect, so leave it as is)
    var probes: [String] = []

    func record(_ name: String, _ ok: Bool, _ detail: String, file: StaticString = #filePath, line: UInt = #line) {
        probes.append("\(name): \(ok ? "反応した" : "反応なし")（\(detail)）")
        XCTAssertTrue(ok, "\(name) を押しても反応しない（\(detail)）", file: file, line: line)
    }

    func printProbes(_ title: String) {
        print("E2E[\(title)] 結果:\n" + probes.map { "E2E   " + $0 }.joined(separator: "\n"))
        probes = []
    }

    /// Switch to QWERTY with the globe key, and back to flick with another press
    func toggleLayout(expect key: String) -> Bool {
        element("globe").tap()
        return element(key).waitForExistence(timeout: 10)
    }




    // MARK: - Left, right, and bottom edges of the keyboard

    // MARK: - Flicks where the finger goes into the neighboring key

    /// How the finger moves
    enum Drag: CaseIterable {
        /// Quickly (XCUITest's default speed)
        case fast
        /// Slowly (many intermediate positions arrive)
        case slow
        /// Press, wait briefly, then move
        case holdThenDrag

        var name: String {
            switch self {
            case .fast: "速い"
            case .slow: "ゆっくり"
            case .holdThenDrag: "少し押してから"
            }
        }
    }

    func drag(from start: XCUICoordinate, dx: CGFloat, dy: CGFloat, _ kind: Drag) {
        let end = start.withOffset(CGVector(dx: dx, dy: dy))
        switch kind {
        case .fast:
            start.press(forDuration: 0.05, thenDragTo: end)
        case .slow:
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: 150, thenHoldForDuration: 0.05)
        case .holdThenDrag:
            start.press(forDuration: 0.3, thenDragTo: end, withVelocity: 400, thenHoldForDuration: 0.1)
        }
    }

    /// Type "か", then flick key. Check that the field becomes "か" + expected (that it was not taken by the neighboring key)
    func checkFlick(_ name: String, key: String, dx: CGFloat, dy: CGFloat, expected: String) {
        for kind in Drag.allCases {
            if !element("flick-あ").exists {
                // If the keyboard closed in the previous case, reopen it
                guard openOurKeyboard() else { return }
            }
            clear()
            element("flick-か").tap()
            guard waitForText("value == %@", "か", timeout: 30) else {
                record("\(name)・\(kind.name)", false, "前の文字「か」が打てない（欄: \(text)）")
                continue
            }
            let target = element("flick-\(key)")
            let frame = target.frame
            drag(from: target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), dx: dx, dy: dy, kind)
            let ok = waitForText("value == %@", "か" + expected, timeout: 8)
            let shown = element("flick-あ").exists
            record("\(name)・\(kind.name)", ok && shown, "キー \(frame)、移動 (\(Int(dx)), \(Int(dy)))、欄 \(text.debugDescription)、キーボード \(shown ? "出ている" : "閉じた")")
        }
    }

    /// Up to inside the next key over (one key = 84pt + 6pt gap)
    let neighbour: CGFloat = 90
}

/// Tests of pressable areas such as the candidate strip, the list header, and the edges (suite extension-e2e-touch)
final class KeyboardExtensionE2ETests: KeyboardExtensionE2ETestCase {
    /// The test that runs first (first by name). Do the extension's first launch, right after restarting the simulator, here
    func test0WarmUpKeyboard() {
        XCTAssertTrue(openOurKeyboard(), "Capsulets のキーボードが出ない")
        // Also finish preparing the conversion engine (the first character loads the dictionary)
        flick("あ")
        XCTAssertTrue(waitForText("value == %@", "あ", timeout: 30), "最初の 1 文字が入らない（欄: \(text)）")
        clear()
    }

    /// Press the candidate cell over its left margin (where there is no text), from the top to the bottom of the strip every 3pt.
    /// Check whether there is a height that does not respond (to see patterns such as only the upper part of the strip not responding)
    func testVerticalScanOfCandidateRow() {
        guard openOurKeyboard() else { return }
        var results: [String] = []
        var dead: [Int] = []
        // The cell's height fills the strip at 34pt. ±17pt from the center of the text frame
        for dy in stride(from: -16, through: 16, by: 3) {
            clear()
            guard type([("あ", -40, 0)], expect: "い") else { return XCTFail("読み「い」が打てない（欄: \(text)）") }
            guard let cell = candidate(where: { $0.count == 1 && $0 != "い" && $0 != "イ" }) else {
                return XCTFail("「い」の候補が見つからない")
            }
            let frame = cell.frame
            let point = CGPoint(x: frame.minX - 8, y: frame.midY + CGFloat(dy))
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            let committed = waitForText("value != %@", "い", timeout: 8)
            results.append("文字の中心から \(dy)pt（y=\(Int(point.y))）: \(committed ? "確定" : "反応なし")")
            if !committed { dead.append(dy) }
        }
        print("E2E[縦の走査] 結果:\n" + results.map { "E2E   " + $0 }.joined(separator: "\n"))
        XCTAssertTrue(dead.isEmpty, "候補の欄の中で反応しない高さがある（文字の中心からの pt）: \(dead)")
    }

    /// Press the close button in the header of the candidate list (opened with the convert key), separately in the upper half and the lower half
    func testPanelHeaderCloseButtonHalves() {
        guard openOurKeyboard() else { return }
        for (half, fraction) in [("上半分", 0.25), ("下半分", 0.75)] {
            clear()
            guard type([("か", 0, 0), ("わ", 0, -40), ("さ", -40, 0)], expect: "かんし") else {
                return XCTFail("読みが打てない（欄: \(text)）")
            }
            app.buttons["変換"].tap()
            let close = element("panel-close")
            guard close.waitForExistence(timeout: 10) else { return XCTFail("候補の一覧が開かない") }
            let frame = close.frame
            tap(at: point(in: frame, fraction))
            let closed = waitFor(close, exists: false) && element("flick-あ").waitForExistence(timeout: 8)
            record("一覧の閉じるボタンの\(half)", closed, "ボタン \(frame)")
            if !closed {
                // Press the lower part to close it
                tap(at: point(in: frame, 0.9))
                _ = waitFor(close, exists: false, timeout: 6)
            }
            // Also check the top edge of the first candidate in the list while here (right below the header)
        }
        // The top edge of the cell of the topmost candidate in the list (right below the header)
        clear()
        if type([("か", 0, 0), ("わ", 0, -40), ("さ", -40, 0)], expect: "かんし") {
            app.buttons["変換"].tap()
            let cell = element("panel-candidate-0")
            if cell.waitForExistence(timeout: 10) {
                let frame = cell.frame
                tap(at: point(in: frame, 0.12))
                let ok = waitForText("value != %@", "かんし", timeout: 8) && !text.contains("かんし")
                    || waitFor(element("panel-close"), exists: false)
                record("一覧の最初の候補の上の端", ok, "セル \(frame)、欄 \(text)")
            }
        }
        printProbes("一覧の見出し")
    }

    /// The keys of the top row in QWERTY, and the top row of the emoji list
    func testQwertyAndEmojiTopRows() {
        guard openOurKeyboard() else { return }
        guard toggleLayout(expect: "key-q") else { return XCTFail("QWERTY にならない") }
        defer {
            // Return to flick for other tests (the layout is remembered next time)
            if element("key-q").exists { _ = toggleLayout(expect: "flick-あ") }
        }
        for (half, fraction) in [("上半分", 0.25), ("下半分", 0.75)] {
            clear()
            let key = element("key-q")
            let frame = key.frame
            tap(at: point(in: frame, fraction))
            record("QWERTY の q の\(half)", waitForText("value == %@", "q", timeout: 8), "キー \(frame)、欄 \(text)")
        }
        // The emoji list (from the face key on the numbers page)
        clear()
        app.buttons["123"].tap()
        let open = element("emoji-open")
        guard open.waitForExistence(timeout: 10) else { return XCTFail("顔のキーがない") }
        open.tap()
        let back = app.buttons["戻る"]
        guard back.waitForExistence(timeout: 10) else { return XCTFail("絵文字の一覧が開かない") }
        for (half, fraction) in [("上半分", 0.25), ("下半分", 0.75)] {
            clear()
            let cell = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'emoji-' AND identifier != 'emoji-open'")).firstMatch
            guard cell.waitForExistence(timeout: 10) else { return XCTFail("絵文字が出ない") }
            let frame = cell.frame
            tap(at: point(in: frame, fraction))
            record("絵文字の一覧の最初の絵文字の\(half)", waitForText("value != %@", "", timeout: 8), "セル \(frame)、欄 \(text)")
        }
        back.tap()
        _ = app.buttons["ABC"].waitForExistence(timeout: 10)
        app.buttons["ABC"].tap()
        printProbes("QWERTY と絵文字")
    }

    /// The keys of the top row of the flick numbers page
    func testNumberLayoutTopRow() {
        guard openOurKeyboard() else { return }
        app.buttons["ABC"].tap()
        guard app.buttons["☆123"].waitForExistence(timeout: 10) else { return XCTFail("英語のページにならない") }
        app.buttons["☆123"].tap()
        guard element("flick-1").waitForExistence(timeout: 10) else { return XCTFail("数字のページにならない") }
        for (half, fraction) in [("上半分", 0.25), ("下半分", 0.75)] {
            clear()
            let frame = element("flick-1").frame
            tap(at: point(in: frame, fraction))
            record("数字の 1 の\(half)", waitForText("value == %@", "1", timeout: 8), "キー \(frame)、欄 \(text)")
        }
        app.buttons["あいう"].tap()
        printProbes("数字のページ")
    }

    /// Press an edge key near the edge of the keyboard (2pt from the key's edge)
    func testKeyboardEdges() {
        guard openOurKeyboard() else { return }
        // Left edge: the switch key in the left column ("ABC" when in Japanese)
        clear()
        let mode = app.buttons["ABC"]
        if mode.waitForExistence(timeout: 10) {
            let frame = mode.frame
            tap(at: CGPoint(x: frame.minX + 2, y: frame.midY))
            let ok = element("flick-a").waitForExistence(timeout: 8)
            record("左の端（切り替えキー）", ok, "キー \(frame)")
            if ok {
                app.buttons["☆123"].tap()
                _ = app.buttons["あいう"].waitForExistence(timeout: 5)
                app.buttons["あいう"].tap()
                _ = element("flick-あ").waitForExistence(timeout: 5)
            }
        }
        // Right edge: the delete key
        clear()
        if type([("あ", 0, 0)], expect: "あ") {
            let frame = element("delete").frame
            tap(at: CGPoint(x: frame.maxX - 2, y: frame.midY))
            record("右の端（削除キー）", waitForText("value == %@", "", timeout: 8), "キー \(frame)、欄 \(text)")
        }
        // Bottom edge: "わ" in the bottom row
        clear()
        let wa = element("flick-わ")
        let waFrame = wa.frame
        tap(at: CGPoint(x: waFrame.midX, y: waFrame.maxY - 2))
        record("下の端（わ）", waitForText("value == %@", "わ", timeout: 8), "キー \(waFrame)、欄 \(text)")
        // Bottom-right corner: return (when nothing has been typed)
        clear()
        let enter = app.buttons["改行"]
        if enter.waitForExistence(timeout: 5) {
            let frame = enter.frame
            tap(at: CGPoint(x: frame.maxX - 2, y: frame.maxY - 2))
            record("右下の角（改行）", waitForText("value == %@", "\n", timeout: 8), "キー \(frame)、欄 \(text.debugDescription)")
        }
        // Bottom-left corner: the globe (switches to QWERTY)
        clear()
        let globe = element("globe")
        let globeFrame = globe.frame
        tap(at: CGPoint(x: globeFrame.minX + 2, y: globeFrame.maxY - 2))
        let switched = element("key-q").waitForExistence(timeout: 8)
        record("左下の角（地球儀）", switched, "キー \(globeFrame)")
        if switched { _ = toggleLayout(expect: "flick-あ") }
        printProbes("キーボードの端")
    }

    /// A candidate of one character with few strokes (a single kanji such as "い" → "胃" and "井")
    func testSparseOneCharacterCandidate() {
        guard openOurKeyboard() else { return }
        logKeyboardElements("開いた")
        checkCandidateSpots(reading: [("あ", -40, 0)], kana: "い", kind: "1文字") { label in
            label.count == 1 && label != "い" && label != "イ"
        }
    }

    /// Candidates with many strokes ("かんじ" → "漢字" and "感じ")
    func testDenseKanjiCandidate() {
        guard openOurKeyboard() else { return }
        checkCandidateSpots(reading: [("か", 0, 0), ("わ", 0, -40), ("さ", -40, 0)], kana: "かんし", kind: "漢字") { label in
            label.count >= 2 && label.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }
    }
}

/// Tests of flicks where the finger goes into the neighboring key (suite extension-e2e-flick).
/// On real devices, when the finger enters a neighboring key in the middle of a flick, that key can take it (for example, "せ" intended but delete happens)
final class KeyboardExtensionFlickE2ETests: KeyboardExtensionE2ETestCase {
    /// Even when only this class is run, do the extension's first launch here
    func test0WarmUpKeyboard() {
        XCTAssertTrue(openOurKeyboard(), "Capsulets のキーボードが出ない")
        // Also finish preparing the conversion engine (the first character loads the dictionary)
        flick("あ")
        XCTAssertTrue(waitForText("value == %@", "あ", timeout: 30), "最初の 1 文字が入らない（欄: \(text)）")
        clear()
    }

    func testFlickIntoNeighbourKeys() {
        guard openOurKeyboard() else { return }
        // An ordinary flick where the finger stays inside the key (for comparison)
        checkFlick("さを右に（キーの中）", key: "さ", dx: 30, dy: 0, expected: "せ")
        checkFlick("あを左に（キーの中）", key: "あ", dx: -30, dy: 0, expected: "い")
        // Up to inside the neighboring key
        checkFlick("さを右の削除キーまで", key: "さ", dx: neighbour, dy: 0, expected: "せ")
        checkFlick("あを左の閉じるキーまで", key: "あ", dx: -neighbour, dy: 0, expected: "い")
        checkFlick("あを下の「た」まで", key: "あ", dx: 0, dy: 56, expected: "お")
        checkFlick("わを上の「や」まで", key: "わ", dx: 0, dy: -56, expected: "ん")
        checkFlick("わを上の「な」まで", key: "わ", dx: 0, dy: -112, expected: "ん")
        checkFlick("はを右の → キーまで", key: "は", dx: neighbour, dy: 0, expected: "へ")
        checkFlick("まを左の切り替えキーまで", key: "ま", dx: -neighbour, dy: 0, expected: "み")
        checkFlick("らを右の変換キーまで", key: "ら", dx: neighbour, dy: 0, expected: "れ")
        printProbes("隣のキーまでのフリック")
    }

    /// Even if a delete-key flick ends over a kana key, that kana is not entered
    func testDeleteFlickEndingOverKanaKey() {
        guard openOurKeyboard() else { return }
        for kind in Drag.allCases {
            clear()
            flick("か")
            flick("か", dx: -40)
            guard waitForText("value == %@", "かき", timeout: 30) else {
                record("削除キーを左の「さ」まで・\(kind.name)", false, "前の文字が打てない（欄: \(text)）")
                continue
            }
            let delete = element("delete")
            let frame = delete.frame
            drag(from: delete.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), dx: -neighbour, dy: 0, kind)
            // The composing text is entirely erased by deleting to the start of the line. Check that "さ" was not entered
            let ok = waitForText("value == %@", "", timeout: 8) && !text.contains("さ")
            record("削除キーを左の「さ」まで・\(kind.name)", ok, "キー \(frame)、欄 \(text.debugDescription)")
        }
        printProbes("削除キーのフリック")
    }
}

/// User dictionary test (suite extension-e2e-dictionary).
/// Register a word in the app's "Register words" (the only keyboard usable in the simulator is Capsulets', so
/// the text field is also typed with this keyboard), then type the reading in the test-typing field and check that the registered word appears as a candidate
final class KeyboardExtensionUserDictionaryE2ETests: KeyboardExtensionE2ETestCase {
    /// Even when only this class is run, do the extension's first launch here
    func test0WarmUpKeyboard() {
        XCTAssertTrue(openOurKeyboard(), "Capsulets のキーボードが出ない")
        flick("あ")
        XCTAssertTrue(waitForText("value == %@", "あ", timeout: 30), "最初の 1 文字が入らない（欄: \(text)）")
        clear()
    }

    /// Scroll the screen up until it appears
    private func scrollTo(_ target: XCUIElement) {
        for _ in 0..<8 where !(target.exists && target.isHittable) {
            app.swipeUp()
        }
    }

    /// Enter the reading typed in the field as is with the commit key (no conversion)
    private func commitTyped() {
        let enter = app.buttons["確定"]
        if enter.waitForExistence(timeout: 10) {
            enter.tap()
        }
    }

    /// Move the "あ" key in a direction and type the same character 3 times
    private func typeThree(dx: CGFloat, dy: CGFloat) {
        for _ in 0..<3 {
            flick("あ", dx: dx, dy: dy)
        }
    }

    func testRegisteredWordAppearsAsCandidate() {
        // Word "えええ", reading "ううう" (a combination that does not appear in ordinary conversion)
        let word = "えええ"
        let reading = "ううう"

        // 1. Add the word with "Register words" in the "Keyboard" tab
        let tab = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "キーボード", XCUIElement.ElementType.navigationBar.rawValue))
            .firstMatch
        guard tab.waitForExistence(timeout: 30) else { return XCTFail("「キーボード」タブが出ない") }
        tab.tap()
        let link = element("user-dictionary")
        // Rows below the fold are not in the accessibility tree yet, so scroll before waiting for the link
        _ = textView.waitForExistence(timeout: 15)
        scrollTo(link)
        guard link.waitForExistence(timeout: 15) else {
            attachScreen("dictionary-link-missing")
            return XCTFail("「単語の登録」が出ない")
        }
        link.tap()
        guard app.navigationBars["単語の登録"].waitForExistence(timeout: 15) else { return XCTFail("単語の登録の画面が開かない") }
        element("user-dictionary-add").tap()
        let wordField = app.textFields["user-dictionary-word"]
        guard wordField.waitForExistence(timeout: 15) else { return XCTFail("単語の入力欄が出ない") }
        wordField.tap()
        guard element("flick-あ").waitForExistence(timeout: 60) else {
            logKeyboardElements("単語の入力欄")
            attachScreen("dictionary-editor-no-keyboard")
            return XCTFail("単語の入力欄にキーボードが出ない")
        }

        // Type the word (flick right gives "え")
        typeThree(dx: 40, dy: 0)
        commitTyped()
        let wordTyped = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", word), object: wordField)], timeout: 20
        ) == .completed
        attachScreen("dictionary-editor-word")
        XCTAssertTrue(wordTyped, "単語の欄に「\(word)」が入らない（欄: \(String(describing: wordField.value))）")

        // Type the reading (flick up gives "う")
        let readingField = app.textFields["user-dictionary-reading"]
        readingField.tap()
        guard element("flick-あ").waitForExistence(timeout: 30) else { return XCTFail("よみの入力欄にキーボードが出ない") }
        typeThree(dx: 0, dy: -40)
        commitTyped()
        let readingTyped = XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", reading), object: readingField)], timeout: 20
        ) == .completed
        attachScreen("dictionary-editor-reading")
        XCTAssertTrue(readingTyped, "よみの欄に「\(reading)」が入らない（欄: \(String(describing: readingField.value))）")

        let save = element("user-dictionary-save")
        XCTAssertTrue(save.isEnabled, "保存ボタンが押せない")
        save.tap()
        let row = element("user-dictionary-row-0")
        guard row.waitForExistence(timeout: 15) else { return XCTFail("登録した単語が一覧に出ない") }
        XCTAssertTrue(row.label.contains(word) && row.label.contains(reading), "一覧の単語が違う: \(row.label)")

        // 2. Go back to the test-typing field and type the reading. The registered word appears as a candidate
        // Go back to the screen with the typing area. The sheet may still be closing, so wait for the back button;
        // if it is not found, swipe from the left edge instead
        let back = app.navigationBars["単語の登録"].buttons.firstMatch
        if back.waitForExistence(timeout: 10) {
            back.tap()
        } else {
            attachScreen("dictionary-back-missing")
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5))
            edge.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        }
        for _ in 0..<8 where !textView.isHittable {
            app.swipeDown()
        }
        guard openOurKeyboard() else { return }
        clear()
        guard type([("あ", 0, -40), ("あ", 0, -40), ("あ", 0, -40)], expect: reading) else {
            return XCTFail("読み「\(reading)」が打てない（欄: \(text)）")
        }
        guard let cell = candidate(where: { $0 == word }) else {
            logKeyboardElements("登録した単語の候補なし")
            attachScreen("dictionary-no-candidate")
            return XCTFail("読み「\(reading)」の候補に、登録した単語「\(word)」が出ない")
        }
        // Pressing the candidate enters the registered word
        let frame = cell.frame
        tap(at: CGPoint(x: frame.midX, y: frame.midY))
        XCTAssertTrue(waitForText("value == %@", word, timeout: 15), "候補をタップしても「\(word)」が入らない（欄: \(text)）")
    }
}
