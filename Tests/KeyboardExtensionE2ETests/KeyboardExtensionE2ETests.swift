import XCTest

/// 本物のキーボード拡張機能（CapsuletsKeyboard）を、Capsulets の「試し打ち」の欄で使うテスト。
/// シミュレータの設定でキーボードを有効にしておく必要がある（.github/scripts/run-tests.sh の extension-e2e）。
/// フルアクセスはオフ（既定）のまま。
///
/// 拡張機能のキーがテストから見えるか（accessibility で取れるか）は環境しだいなので、
/// 見えたものをログに出してから、見えるものを使って操作する
final class KeyboardExtensionE2ETests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = true
        // 場所ごとに打ち直すので、既定（180 秒）より長く取る
        executionTimeAllowance = 900
        app = XCUIApplication()
        app.launch()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private var textView: XCUIElement { app.textViews.firstMatch }
    private var text: String { (textView.value as? String) ?? "" }

    private func attachScreen(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 見えている要素のうち、キーボードに関係しそうなものをログに出す（どこまで見えるかを確かめるため）
    private func logKeyboardElements(_ when: String) {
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

    /// 「キーボード」タブの試し打ちの欄を開いて、Capsulets のキーボードが出るまで切り替える
    private func openOurKeyboard(file: StaticString = #filePath, line: UInt = #line) -> Bool {
        // タブの要素の種類は iOS の版で変わるので、名前で探す
        let tab = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ AND elementType != %d", "キーボード", XCUIElement.ElementType.navigationBar.rawValue))
            .firstMatch
        guard tab.waitForExistence(timeout: 30) else {
            print("E2E[タブなし]\n" + app.debugDescription.split(separator: "\n").prefix(120).joined(separator: "\n"))
            attachScreen("no-tab")
            XCTFail("キーボードのタブがない", file: file, line: line)
            return false
        }
        tab.tap()
        XCTAssertTrue(textView.waitForExistence(timeout: 15), "試し打ちの欄がない", file: file, line: line)
        textView.tap()
        // ほかのキーボードが出ていたら、地球儀（次のキーボード）で切り替える
        for attempt in 0..<4 {
            // 起動し直した直後は、拡張機能の読み込みに時間がかかる
            if element("flick-あ").waitForExistence(timeout: attempt == 0 ? 40 : 10) {
                return true
            }
            logKeyboardElements("切り替え \(attempt)")
            attachScreen("keyboard-\(attempt)")
            let next = app.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@",
                ["Next keyboard", "次のキーボード", "Next Keyboard"], ["Next keyboard", "NextKeyboard"])).firstMatch
            if next.exists {
                next.tap()
                continue
            }
            // 地球儀が見えないときは、キーボードの下の左（ホームボタンのない機種で地球儀が出る場所）を押してみる
            let keyboard = app.keyboards.firstMatch
            guard keyboard.exists else { break }
            let frame = keyboard.frame
            let window = app.windows.firstMatch.frame
            let y = frame.maxY + 8 < window.maxY ? (frame.maxY + window.maxY) / 2 : frame.maxY - 20
            print("E2E[切り替え \(attempt)] 地球儀の場所を押す: (30, \(y))")
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 30, dy: y)).tap()
        }
        logKeyboardElements("見つからない")
        attachScreen("no-keyboard")
        XCTFail("Capsulets のキーボードのキー（flick-あ）が見えない", file: file, line: line)
        return false
    }

    private func clear() {
        let button = app.buttons["消去"]
        if button.exists, button.isEnabled {
            button.tap()
        }
        _ = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '' OR value == nil"), object: textView)], timeout: 5)
    }

    private func flick(_ key: String, dx: CGFloat = 0, dy: CGFloat = 0) {
        let start = element("flick-\(key)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        if dx == 0, dy == 0 {
            start.tap()
        } else {
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: dx, dy: dy)))
        }
    }

    private func waitForText(_ predicate: String, _ argument: String, timeout: TimeInterval = 10) -> Bool {
        XCTWaiter.wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate, argument), object: textView)],
            timeout: timeout
        ) == .completed
    }

    /// 読みを打つ。打てた（欄に読みが出た）かを返す
    private func type(_ reading: [(String, CGFloat, CGFloat)], expect: String) -> Bool {
        for (key, dx, dy) in reading {
            flick(key, dx: dx, dy: dy)
        }
        return waitForText("value == %@", expect)
    }

    private func candidate(where match: (String) -> Bool) -> XCUIElement? {
        let cells = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-'"))
        for index in 0..<min(cells.count, 12) {
            let cell = cells.element(boundBy: index)
            if cell.exists, match(cell.label) { return cell }
        }
        return nil
    }

    /// セルの中の場所（point: セルの左上からの pt）
    private struct Spot {
        let name: String
        let point: (CGRect) -> CGVector
    }

    /// frame は accessibility が返す候補の枠（文字の大きさだけ）。製品のセルは、その左右に 12pt の余白があり、
    /// 高さは欄いっぱい（34pt）。文字の枠の中（インクのない所を含む）と、余白の両方を押す
    private let spots: [Spot] = [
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

    /// 読みを打って候補を 1 つ選び、セルの中のいろいろな場所をタップして、それぞれ確定するかを確かめる
    private func checkCandidateSpots(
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
            let committed = waitForText("value != %@", kana, timeout: 4)
            results.append("\(spot.name): \(committed ? "確定" : "反応なし")（候補 \(label)、セル \(frame)、欄 \(text)）")
            XCTAssertTrue(committed, "[\(kind)] 候補「\(label)」の\(spot.name)をタップしても確定しない（セル \(frame)）")
        }
        print("E2E[\(kind)] 結果:\n" + results.map { "E2E   " + $0 }.joined(separator: "\n"))
    }

    /// 候補のセルを、左の余白（文字のない所）の上で、欄の上から下まで 3pt おきに押す。
    /// 反応しない高さがあるかを調べる（欄の上のほうだけ反応しない、などの形を見るため）
    func testVerticalScanOfCandidateRow() {
        guard openOurKeyboard() else { return }
        var results: [String] = []
        var dead: [Int] = []
        // セルの高さは欄いっぱいの 34pt。文字の枠の中心から ±17pt
        for dy in stride(from: -16, through: 16, by: 3) {
            clear()
            guard type([("あ", -40, 0)], expect: "い") else { return XCTFail("読み「い」が打てない（欄: \(text)）") }
            guard let cell = candidate(where: { $0.count == 1 && $0 != "い" && $0 != "イ" }) else {
                return XCTFail("「い」の候補が見つからない")
            }
            let frame = cell.frame
            let point = CGPoint(x: frame.minX - 8, y: frame.midY + CGFloat(dy))
            app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y)).tap()
            let committed = waitForText("value != %@", "い", timeout: 4)
            results.append("文字の中心から \(dy)pt（y=\(Int(point.y))）: \(committed ? "確定" : "反応なし")")
            if !committed { dead.append(dy) }
        }
        print("E2E[縦の走査] 結果:\n" + results.map { "E2E   " + $0 }.joined(separator: "\n"))
        XCTAssertTrue(dead.isEmpty, "候補の欄の中で反応しない高さがある（文字の中心からの pt）: \(dead)")
    }

    /// 字画の少ない 1 文字の候補（「い」→「胃」「井」など、漢字 1 文字）
    func testSparseOneCharacterCandidate() {
        guard openOurKeyboard() else { return }
        logKeyboardElements("開いた")
        checkCandidateSpots(reading: [("あ", -40, 0)], kana: "い", kind: "1文字") { label in
            label.count == 1 && label != "い" && label != "イ"
        }
    }

    /// 字画の多い候補（「かんじ」→「漢字」「感じ」）
    func testDenseKanjiCandidate() {
        guard openOurKeyboard() else { return }
        checkCandidateSpots(reading: [("か", 0, 0), ("わ", 0, -40), ("さ", -40, 0)], kana: "かんし", kind: "漢字") { label in
            label.count >= 2 && label.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
        }
    }
}
