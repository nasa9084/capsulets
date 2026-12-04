import XCTest

/// 候補の欄の、押して反応する範囲。セルの中心（文字の上）だけでなく、文字のない所を押しても選ばれるか。
///
/// 実機では、候補を押しても何も起きないことがある（字画の多い漢字ほど反応しやすい印象）。
/// これはテスト用アプリ（ふつうのアプリの中のキーボード）の上でのテストなので、
/// キーボード拡張機能に特有の現象は再現しないかもしれない（拡張機能そのものは KeyboardExtensionE2ETests）
final class CandidateHitAreaUITests: KeyboardUITestCase {
    override func setUp() {
        super.setUp()
        // 1 つのテストで何度もやり直すので、既定（180 秒）より長く取る
        executionTimeAllowance = 600
    }

    /// 候補の欄のセルの範囲。accessibility が返す枠は文字の大きさだけなので、
    /// 製品のセルの形（左右に 12pt の余白、高さは欄いっぱいの 34pt）に広げて、押せるはずの範囲を作る
    /// scale: テスト用アプリがキーボードを縮めて出しているときの倍率（広い画面のテスト）
    static func cellArea(_ element: XCUIElement, scale: CGFloat = 1) -> CGRect {
        let text = element.frame
        guard element.identifier.hasPrefix("candidate-") else { return text }
        let width = max(text.width + 24 * scale, 44 * scale)
        return CGRect(x: text.midX - width / 2, y: text.midY - 17 * scale, width: width, height: 34 * scale)
    }

    /// 起動時の設定から、テスト用アプリがキーボードを縮めている倍率を出す
    func scale(_ settings: [String: String]) -> CGFloat {
        guard let width = settings["HOST_WIDTH"].flatMap(Double.init) else { return 1 }
        return min(1, app.windows.firstMatch.frame.width / CGFloat(width))
    }

    /// セルの中の場所（セルの左上からの pt）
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

    /// 画面の座標で押す（要素の中心ではなく）
    func tap(at point: CGPoint) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
    }

    func tap(_ cell: XCUIElement, _ spot: Spot, scale: CGFloat = 1) {
        let frame = Self.cellArea(cell, scale: scale)
        let offset = spot.offset(frame)
        tap(at: CGPoint(x: frame.minX + offset.dx, y: frame.minY + offset.dy))
    }

    /// 候補の欄に出ている候補のうち、条件に合うもの
    func candidate(where match: (String) -> Bool) -> XCUIElement? {
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'candidate-[0-9]+'"))
        for index in 0..<min(cells.count, 15) {
            let cell = cells.element(boundBy: index)
            if cell.exists, match(cell.label) { return cell }
        }
        return nil
    }

    /// 読みを打ち、条件に合う候補のセルの、いろいろな場所を押す。どの場所でも確定すること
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

    // MARK: - 文字の形

    /// 字画の少ない 1 文字（「い」→「井」「胃」など）
    func testSparseOneCharacterCandidate() {
        checkSpots(type: "い", kind: "1文字") { $0.count == 1 && $0 != "い" }
    }

    /// ひらがなそのものの候補（文字の形がいちばん細い）
    func testHiraganaCandidate() {
        checkSpots(type: "い", kind: "ひらがな") { $0 == "い" }
    }

    /// 字画の多い、長い候補（「かんじ」→「漢字」「感じ」）
    func testWideKanjiCandidate() {
        checkSpots(type: "かんし", kind: "漢字") { label in
            label.count >= 2 && label.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }
    }

    // MARK: - 欄の中の位置

    /// 左端（画面の端）の候補の左側と、見えている最後の候補の右側
    func testFirstAndLastVisibleCandidates() {
        // 見えているかは、キーボードを置いた範囲（keyboard-area）の右端で決める。
        // テスト用アプリでは、キーボード（約 381pt）が画面（466pt）より狭いので、画面の右端では欄の外の候補を選んでしまう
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
                    // 1 つずつ問い合わせると遅いので、番号で直接たどり、欄からはみ出たところでやめる
                    // （製品は欄に見えている候補だけを accessibility に出すので、exists でも止まる）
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

    /// 欄を横にスクロールしたあとに出てきた候補
    func testCandidateAfterScrolling() {
        launch()
        typeKana("かんし")
        let first = element("candidate-0")
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let start = first.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -250, dy: 0)))
        // スクロールしただけでは選ばれない
        XCTAssertFalse(wait(for: element("marked"), "label == %@", "M:", timeout: 1.5), "スクロールで候補が選ばれた")
        // 見えているかは、キーボードを置いた範囲（keyboard-area）で決める。
        // 製品は欄に全部見えている候補だけを accessibility に出すので、途中の番号が無くても止めずに全部見る
        let area = element("keyboard-area").exists ? element("keyboard-area").frame : app.windows.firstMatch.frame
        // スクロールが止まるのを待つ（UIKit の欄は、指を離したあとも少し動く）
        Thread.sleep(forTimeInterval: 1.5)
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier MATCHES 'candidate-[0-9]+'"))
        var seen: [String] = []
        var target: XCUIElement?
        for index in 0..<min(cells.count, 30) {
            let cell = cells.element(boundBy: index)
            guard cell.exists else { continue }
            let text = cell.frame
            seen.append("\(cell.identifier) \(cell.label) \(text) hittable=\(cell.isHittable)")
            // 文字の中心が欄（キーボードを置いた範囲）の中にあり、左端の候補でないもの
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

    /// 候補のない所（欄の左端の余白、2 つのセルの境目）。落ちないこと、境目では隣のどちらかが選ばれること
    func testBlankAreasDoNotCrash() {
        launch()
        typeKana("い")
        let first = element("candidate-0")
        XCTAssertTrue(first.waitForExistence(timeout: 15))
        let frame = Self.cellArea(first)
        // 欄の左端の余白（最初の候補より左）
        tap(at: CGPoint(x: frame.minX - 2, y: frame.midY))
        XCTAssertEqual(app.state, .runningForeground, "落ちた")
        XCTAssertTrue(element("flick-あ").exists)
        // セルの境目。どちらかが選ばれる（何も選ばれない、ということがないか）
        tap(at: CGPoint(x: frame.maxX, y: frame.midY))
        XCTAssertEqual(app.state, .runningForeground, "落ちた")
        XCTAssertTrue(wait(for: element("marked"), "label == %@", "M:", timeout: 5), "セルの境目を押しても、どちらも選ばれない")
    }

    // MARK: - クリップボードのボタン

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

    /// クリップボードのボタンより右の、何もない所。何も入らないこと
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

    // MARK: - 広い画面

    func testWideLayoutSpots() {
        let corners = [Self.spots[1], Self.spots[4], Self.spots[6]]
        for alignment in ["leading", "center", "trailing"] {
            checkSpots(
                corners, settings: ["HOST_WIDTH": "620", "WIDE_ALIGNMENT": alignment],
                type: "い", kind: "広い画面・\(alignment)"
            ) { $0.count == 1 && $0 != "い" }
        }
    }

    // MARK: - 候補の一覧（変換キーで開く）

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

/// PR のたびに動かす、候補の欄の押せる範囲の確かめ（スイート smoke）
final class CandidateHitAreaSmokeUITests: KeyboardUITestCase {
    /// 字画の少ない 1 文字の候補の、文字のない角（左の余白の下のほう）を押しても確定する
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
