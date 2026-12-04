import XCTest

/// The area of the candidate strip that responds to presses. Whether pressing places without text, not just the cell's center (over the text), selects it.
///
/// On real devices, pressing a candidate sometimes does nothing (it seems more likely with kanji of many strokes).
/// These are tests on the test app (a keyboard inside an ordinary app),
/// so phenomena specific to the keyboard extension may not reproduce (the extension itself is tested in KeyboardExtensionE2ETests)
final class CandidateHitAreaUITests: KeyboardUITestCase {
    override func setUp() {
        super.setUp()
        // One test repeats many times, so allow longer than the default (180 seconds)
        executionTimeAllowance = 600
    }

    /// The extent of a candidate cell in the strip. The frame accessibility returns is only the size of the text,
    /// so widen it to the product's cell shape (12pt margins on each side, and the strip's full 34pt height) to make the range that should be pressable
    /// scale: the ratio at which the test app shrinks the keyboard (for wide-screen tests)
    static func cellArea(_ element: XCUIElement, scale: CGFloat = 1) -> CGRect {
        let text = element.frame
        guard element.identifier.hasPrefix("candidate-") else { return text }
        let width = max(text.width + 24 * scale, 44 * scale)
        return CGRect(x: text.midX - width / 2, y: text.midY - 17 * scale, width: width, height: 34 * scale)
    }

    /// From the launch settings, work out the ratio at which the test app shrinks the keyboard
    func scale(_ settings: [String: String]) -> CGFloat {
        guard let width = settings["HOST_WIDTH"].flatMap(Double.init) else { return 1 }
        return min(1, app.windows.firstMatch.frame.width / CGFloat(width))
    }

    /// A position inside the cell (pt from the cell's top-left)
    struct Spot {
        let name: String
        let offset: (CGRect) -> CGVector
    }

    static let spots: [Spot] = [
        Spot(name: "中央（文字の上）") { CGVector(dx: $0.width / 2, dy: $0.height / 2) },
        Spot(name: "左上の角") { _ in CGVector(dx: 3, dy: 3) },
        Spot(name: "右上の角") { CGVector(dx: $0.width - 3, dy: 3) },
        Spot(name: "左下の角") { CGVector(dx: 3, dy: $0.height - 3) },
        Spot(name: "右下の角") { CGVector(dx: $0.width - 3, dy: $0.height - 3) },
        Spot(name: "左の余白") { CGVector(dx: 5, dy: $0.height / 2) },
        Spot(name: "右の余白") { CGVector(dx: $0.width - 5, dy: $0.height / 2) },
        Spot(name: "上の端") { CGVector(dx: $0.width / 2, dy: 2) },
        Spot(name: "下の端") { CGVector(dx: $0.width / 2, dy: $0.height - 2) },
    ]

    /// Press at screen coordinates (not the center of the element)
    func tap(at point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    func tap(_ cell: XCUIElement, _ spot: Spot, scale: CGFloat = 1) {
        let frame = Self.cellArea(cell, scale: scale)
        let offset = spot.offset(frame)
        tap(at: CGPoint(x: frame.minX + offset.dx, y: frame.minY + offset.dy))
    }

    /// The candidates shown in the strip that satisfy the condition
    func candidate(where match: (String) -> Bool) -> XCUIElement? {
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'candidate-[0-9]+'"))
        for index in 0..<min(cells.count, 15) {
            let cell = cells.element(boundBy: index)
            if cell.exists, match(cell.label) { return cell }
        }
        return nil
    }

    /// Type a reading and press various positions of the cell of a matching candidate. It must commit at every position
    func checkSpots(
        _ spots: [Spot] = CandidateHitAreaUITests.spots, settings: [String: String] = [:],
        type reading: String, kind: String, match: @escaping (String) -> Bool,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        var results: [String] = []
        for spot in spots {
            launch(settings: settings)
            typeKana(reading)
            guard let cell = candidate(where: match), cell.waitForExistence(timeout: 15) else {
                return XCTFail("[\(kind)] 「\(reading)」の候補が見つからない", file: file, line: line)
            }
            let label = cell.label
            let factor = scale(settings)
            let frame = Self.cellArea(cell, scale: factor)
            tap(cell, spot, scale: factor)
            let ok = wait(for: element("marked"), "label == %@", "M:", timeout: 5)
            results.append("\(spot.name): \(ok ? "確定" : "反応なし")（候補 \(label)、セル \(frame)）")
            XCTAssertTrue(ok, "[\(kind)] 候補「\(label)」の\(spot.name)を押しても確定しない（セル \(frame)）", file: file, line: line)
            if ok {
                XCTAssertTrue(committed.hasPrefix(label), "[\(kind)] 押した候補と違うものが入った: \(committed)（候補 \(label)）", file: file, line: line)
            }
        }
        print("HIT[\(kind)]\n" + results.map { "HIT   " + $0 }.joined(separator: "\n"))
    }

    // MARK: - Shapes of characters

    /// A single character with few strokes ("い" → "井", "胃", and so on)
    func testSparseOneCharacterCandidate() {
        checkSpots(type: "い", kind: "1文字") { $0.count == 1 && $0 != "い" }
    }

    /// A candidate that is hiragana itself (the thinnest character shape)
    func testHiraganaCandidate() {
        checkSpots(type: "い", kind: "ひらがな") { $0 == "い" }
    }

    /// A long candidate with many strokes ("かんじ" → "漢字", "感じ")
    func testWideKanjiCandidate() {
        checkSpots(type: "かんし", kind: "漢字") { label in
            label.count >= 2 && label.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }
    }

    // MARK: - Positions in the strip

    /// The left side of the leftmost candidate (the screen edge), and the right side of the last visible candidate
    func testFirstAndLastVisibleCandidates() {
        // Whether it is visible is decided by the right edge of the area where the keyboard is placed (keyboard-area).
        // In the test app, the keyboard (about 381pt) is narrower than the screen (466pt), so at the screen's right edge a candidate outside the strip would be chosen
        let keyboardRight = {
            let area = self.element("keyboard-area")
            return area.exists ? area.frame.maxX : self.app.windows.firstMatch.frame.maxX
        }
        for (name, pick) in [("左端", 0), ("見えている最後", -1)] {
            for spot in [Self.spots[1], Self.spots[6]] {
                launch()
                typeKana("かんし")
                XCTAssertTrue(element("candidate-0").waitForExistence(timeout: 15))
                var target = element("candidate-0")
                if pick == -1 {
                    // Asking one by one is slow, so walk by index directly and stop when it goes past the strip
                    // (the product exposes only the candidates visible in the strip to accessibility, so it stops with exists too)
                    let right = keyboardRight()
                    for index in 1..<10 {
                        let cell = element("candidate-\(index)")
                        guard cell.exists, cell.isHittable, Self.cellArea(cell).maxX <= right - 4 else { break }
                        target = cell
                    }
                    XCTAssertLessThanOrEqual(Self.cellArea(target).maxX, right, "選んだ候補が欄の外にある")
                }
                let label = target.label
                tap(target, spot)
                XCTAssertTrue(
                    wait(for: element("marked"), "label == %@", "M:", timeout: 5),
                    "\(name)の候補「\(label)」の\(spot.name)を押しても確定しない（セル \(Self.cellArea(target))）"
                )
                XCTAssertTrue(committed.hasPrefix(label), "押した候補と違うものが入った: \(committed)（候補 \(label)）")
            }
        }
    }

    /// Candidates that appear after scrolling the strip sideways
    func testCandidateAfterScrolling() {
        launch()
        typeKana("かんし")
        let first = element("candidate-0")
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -250, dy: 0)))
        // Merely scrolling does not select
        XCTAssertFalse(wait(for: element("marked"), "label == %@", "M:", timeout: 1.5), "スクロールで候補が選ばれた")
        // Whether it is visible is decided by the area where the keyboard is placed (keyboard-area).
        // The product exposes to accessibility only candidates fully visible in the strip, so do not stop at a missing index; look at all of them
        let area = element("keyboard-area").exists ? element("keyboard-area").frame : app.windows.firstMatch.frame
        // Wait for scrolling to stop (a UIKit strip keeps moving a little after the finger lifts)
        Thread.sleep(forTimeInterval: 1.5)
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'candidate-[0-9]+'"))
        var seen: [String] = []
        var target: XCUIElement?
        for index in 0..<min(cells.count, 30) {
            let cell = cells.element(boundBy: index)
            guard cell.exists else { continue }
            let text = cell.frame
            seen.append("\(cell.identifier) \(cell.label) \(text) hittable=\(cell.isHittable)")
            // The center of the text is inside the strip (the area where the keyboard is placed) and it is not the leftmost candidate
            if target == nil, cell.identifier != "candidate-0",
               text.midX > area.minX + 20, text.midX < area.maxX - 20 {
                target = cell
            }
        }
        print("HIT[スクロール後] 範囲 \(area)\n" + seen.map { "HIT   " + $0 }.joined(separator: "\n"))
        guard let target else { return XCTFail("スクロールしたあとに押せる候補がない（見えた候補: \(seen)）") }
        XCTAssertNotEqual(target.identifier, "candidate-0", "スクロールしていない")
        let label = target.label
        tap(target, Self.spots[2])
        XCTAssertTrue(wait(for: element("marked"), "label == %@", "M:", timeout: 5), "スクロールしたあとの候補「\(label)」の角を押しても確定しない")
        XCTAssertTrue(committed.hasPrefix(label), "押した候補と違うものが入った: \(committed)（候補 \(label)）")
    }

    /// Places with no candidate (the margin at the strip's left end, the boundary between two cells). It must not crash, and at a boundary one of the two neighbors is selected
    func testBlankAreasDoNotCrash() {
        launch()
        typeKana("い")
        let first = element("candidate-0")
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let frame = Self.cellArea(first)
        // The margin at the strip's left end (left of the first candidate)
        tap(at: CGPoint(x: frame.minX - 2, y: frame.midY))
        XCTAssertEqual(app.state, .runningForeground, "落ちた")
        XCTAssertTrue(element("flick-あ").exists)
        // The boundary between cells. One of them is selected (check that nothing being selected does not happen)
        tap(at: CGPoint(x: frame.maxX, y: frame.midY))
        XCTAssertEqual(app.state, .runningForeground, "落ちた")
        XCTAssertTrue(wait(for: element("marked"), "label == %@", "M:", timeout: 5), "セルの境目を押しても、どちらも選ばれない")
    }

    // MARK: - Clipboard button

    func testClipboardButtonSpots() {
        for spot in Self.spots {
            launch(before: "前", clipboard: "コピー")
            let button = element("candidate-clipboard")
            XCTAssertTrue(button.waitForExistence(timeout: 15))
            tap(button, spot)
            XCTAssertTrue(
                wait(for: element("committed"), "label == %@", "C:前コピー|", timeout: 5),
                "クリップボードのボタンの\(spot.name)を押しても入らない（ボタン \(Self.cellArea(button))）"
            )
        }
    }

    /// The empty area to the right of the clipboard button. Nothing must be entered
    func testEmptyAreaRightOfClipboardDoesNothing() {
        launch(before: "前", clipboard: "コピー")
        let button = element("candidate-clipboard")
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        let window = app.windows.firstMatch.frame
        let area = Self.cellArea(button)
        tap(at: CGPoint(x: min(area.maxX + 60, window.maxX - 10), y: area.midY))
        XCTAssertFalse(wait(for: element("committed"), "label != %@", "C:前|", timeout: 1.5), "何もない所を押したら入った: \(committed)")
        XCTAssertEqual(app.state, .runningForeground)
    }

    // MARK: - Wide screen

    func testWideLayoutSpots() {
        let corners = [Self.spots[1], Self.spots[4], Self.spots[6]]
        for alignment in ["leading", "center", "trailing"] {
            checkSpots(
                corners, settings: ["HOST_WIDTH": "620", "WIDE_ALIGNMENT": alignment],
                type: "い", kind: "広い画面・\(alignment)"
            ) { $0.count == 1 && $0 != "い" }
        }
    }

    // MARK: - Candidate list (opened with the convert key)

    func testPanelCandidateSpots() {
        for spot in [Self.spots[0], Self.spots[1], Self.spots[4], Self.spots[5], Self.spots[6]] {
            launch()
            typeKanji()
            app.buttons["変換"].tap()
            let cell = element("panel-candidate-1")
            XCTAssertTrue(cell.waitForExistence(timeout: 15))
            let label = cell.label
            tap(cell, spot)
            XCTAssertTrue(
                wait(for: element("marked"), "label == %@", "M:", timeout: 5),
                "一覧の候補「\(label)」の\(spot.name)を押しても確定しない（セル \(cell.frame)）"
            )
        }
    }
}

/// Check of the strip's pressable area that runs on every PR (suite smoke)
final class CandidateHitAreaSmokeUITests: KeyboardUITestCase {
    /// Pressing the empty corner (the lower part of the left margin) of a single-character candidate with few strokes also commits it
    func testCornerOfSparseCandidateCommits() {
        launch()
        typeKana("い")
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'candidate-[0-9]+' AND label != 'い'"))
        let cell = cells.firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 15), "候補が出ない")
        let label = cell.label
        let frame = CandidateHitAreaUITests.cellArea(cell)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: frame.minX + 3, dy: frame.maxY - 3)).tap()
        XCTAssertTrue(wait(for: element("marked"), "label == %@", "M:", timeout: 5), "候補「\(label)」の左下の角を押しても確定しない（セル \(frame)）")
        XCTAssertTrue(committed.hasPrefix(label))
    }
}
