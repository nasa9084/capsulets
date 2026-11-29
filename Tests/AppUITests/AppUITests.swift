import XCTest

/// アプリ本体の画面を操作するテストの土台。起動のたびに、前回のテストで保存したデータは消える
class AppUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// keepData: 前回の起動で保存したものを残す（保存されたかを確かめるため）
    func launch(_ capsulet: String, keepData: Bool = false, environment: [String: String] = [:]) {
        app.launchEnvironment = environment
        app.launchEnvironment["CAPSULET"] = capsulet
        app.launchEnvironment["KEEP_DATA"] = keepData ? "1" : "0"
        app.launch()
    }

    func relaunch(_ capsulet: String) {
        app.terminate()
        launch(capsulet, keepData: true)
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func text(containing text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Picker の行に出ている今の値。値は label に入ることも value に入ることもある
    func pickerShows(_ title: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 15), "\(title) の行が出ない", file: file, line: line)
        let shown = row.label.contains(text) || (row.value as? String)?.contains(text) == true
            || app.staticTexts[text].exists
        XCTAssertTrue(
            shown, "\(title) に \(text) が出ていない（label: \(row.label)、value: \(String(describing: row.value))）",
            file: file, line: line
        )
    }

    func assertExists(_ element: XCUIElement, _ message: String, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), message, file: file, line: line)
    }

    func assertGone(_ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, message, file: file, line: line)
    }

    /// 行を左にスワイプして削除する（ボタンの名前は端末の言語による）
    func swipeToDelete(_ row: XCUIElement) {
        row.swipeLeft()
        let button = app.buttons.matching(NSPredicate(format: "label IN %@", ["Delete", "削除"])).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "削除ボタンが出ない")
        button.tap()
    }
}

/// ごはんくじ
final class FortuneMealUITests: AppUITestCase {
    private func header(_ selected: Int, _ total: Int) -> XCUIElement {
        app.staticTexts["候補（\(selected) / \(total) 件を選択中）"]
    }

    private func draw() -> String {
        app.buttons["くじを引く"].tap()
        assertExists(app.staticTexts["今日のごはんは"], "くじの結果が出ない", timeout: 10)
        return element("meal-result").label
    }

    func testDrawPicksOneOfDefaultMeals() {
        launch("fortuneMeal")
        assertExists(header(8, 8), "最初の候補 8 件が出ない")
        let result = draw()
        XCTAssertTrue(
            ["カレー", "ラーメン", "寿司", "パスタ", "牛丼", "定食", "ハンバーガー", "そば"].contains(result),
            "候補にないものが出た: \(result)"
        )
    }

    func testPresetLimitsTheDraw() {
        launch("fortuneMeal")
        assertExists(app.buttons["さっぱり"], "プリセットが出ない")
        app.buttons["さっぱり"].tap()
        assertExists(header(3, 8), "プリセットで選び直されない")
        for _ in 0..<2 {
            let result = draw()
            XCTAssertTrue(["寿司", "そば", "定食"].contains(result), "プリセットにないものが出た: \(result)")
        }
    }

    func testDeselectAllDisablesDrawAndSingleSelectionAlwaysWins() {
        launch("fortuneMeal")
        element("meal-select").tap()
        app.buttons["すべて解除"].tap()
        assertExists(header(0, 8), "すべて解除されない")
        XCTAssertFalse(app.buttons["くじを引く"].isEnabled)
        element("meal-カレー").tap()
        assertExists(header(1, 8), "1 件だけ選べない")
        XCTAssertEqual(draw(), "カレー")
        element("meal-select").tap()
        app.buttons["すべて選択"].tap()
        assertExists(header(8, 8), "すべて選択されない")
    }

    func testAddMealIsSavedAndCanBeDeleted() {
        launch("fortuneMeal")
        element("meal-add").tap()
        let field = app.textFields.firstMatch
        assertExists(field, "追加の入力欄が出ない")
        field.typeText("Yakitori")
        app.buttons["追加"].tap()
        assertExists(element("meal-Yakitori"), "追加した候補が出ない")
        assertExists(header(9, 9), "件数が増えない")
        // 起動し直しても残っている
        relaunch("fortuneMeal")
        assertExists(element("meal-Yakitori"), "追加した候補が保存されていない")
        swipeToDelete(element("meal-Yakitori"))
        assertGone(element("meal-Yakitori"), "削除できない")
        assertExists(header(8, 8), "件数が戻らない")
    }

    func testSavePresetFromCurrentSelection() {
        launch("fortuneMeal")
        element("meal-select").tap()
        app.buttons["すべて解除"].tap()
        element("meal-パスタ").tap()
        app.buttons["＋ 保存"].tap()
        let field = app.textFields.firstMatch
        assertExists(field, "プリセットの名前の入力欄が出ない")
        field.typeText("Italian")
        app.buttons["保存"].tap()
        assertExists(app.buttons["Italian"], "プリセットが増えない")
        element("meal-select").tap()
        app.buttons["すべて選択"].tap()
        assertExists(header(8, 8), "すべて選択されない")
        app.buttons["Italian"].tap()
        assertExists(header(1, 8), "保存したプリセットで選び直されない")
    }

    /// 並び順は名前順（読みの五十音順）が既定。追加順に変えると、保存した順に並ぶ
    func testSortOrder() {
        launch("fortuneMeal")
        assertExists(element("meal-ラーメン"), "候補が出ない")
        XCTAssertLessThan(element("meal-寿司").frame.minY, element("meal-ラーメン").frame.minY, "名前順になっていない")
        element("meal-sort").tap()
        app.buttons["追加順"].tap()
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                self.element("meal-ラーメン").frame.minY < self.element("meal-寿司").frame.minY
            },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, "追加順にならない")
    }

    /// お店を登録すると、結果に道案内のボタンが出る
    func testPlaceShowsDirectionsButtonAfterDraw() {
        launch("fortuneMeal")
        element("meal-info-カレー").tap()
        let place = app.textFields["リンク、住所、または店名"]
        assertExists(place, "お店の入力欄が出ない")
        place.tap()
        place.typeText("Sapporo Station")
        app.buttons["完了"].tap()
        assertExists(text(containing: "Sapporo Station"), "候補の行にお店が出ない")
        element("meal-select").tap()
        app.buttons["すべて解除"].tap()
        element("meal-カレー").tap()
        XCTAssertEqual(draw(), "カレー")
        assertExists(app.buttons["道案内"], "道案内のボタンが出ない")
    }
}

/// キーボードの設定・定型文・ログの画面
final class KeyboardSettingsUITests: AppUITestCase {
    func testSettingsAreSaved() {
        launch("keyboard")
        assertExists(app.buttons["左"], "広い画面での位置が出ない")
        app.buttons["左"].tap()

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "行削除フリックの感度")).firstMatch.tap()
        assertExists(app.buttons["敏感"], "感度の選択肢が出ない")
        app.buttons["敏感"].tap()
        pickerShows("行削除フリックの感度", "敏感")

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "キーボードの色")).firstMatch.tap()
        assertExists(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "緑")).firstMatch, "色の選択肢が出ない")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "緑")).firstMatch.tap()
        assertExists(app.buttons["左"], "色を選んだあと設定の画面に戻らない")

        relaunch("keyboard")
        assertExists(app.buttons["左"], "設定の画面が出ない")
        XCTAssertTrue(app.buttons["左"].isSelected, "広い画面での位置が保存されていない")
        // 起動し直しても残っている
        pickerShows("行削除フリックの感度", "敏感")
        pickerShows("キーボードの色", "緑")
    }

    func testSnippetCrud() {
        launch("keyboard")
        app.buttons["定型文"].tap()
        assertExists(text(containing: "定型文がありません"), "空のときの案内が出ない")
        app.buttons["追加"].tap()
        let editor = app.textViews.firstMatch
        assertExists(editor, "定型文の入力欄が出ない")
        editor.typeText("Hello snippet")
        app.buttons["保存"].tap()
        let row = app.buttons["Hello snippet"]
        assertExists(row, "追加した定型文が出ない")

        // 編集
        row.tap()
        assertExists(app.textViews.firstMatch, "編集の入力欄が出ない")
        app.textViews.firstMatch.typeText(" again")
        app.buttons["保存"].tap()
        let edited = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "again")).firstMatch
        assertExists(edited, "編集した定型文が出ない")

        // 起動し直しても残っている（キーボードはここで保存したものを読む）
        relaunch("keyboard")
        app.buttons["定型文"].tap()
        assertExists(edited, "定型文が保存されていない")
        swipeToDelete(edited)
        assertExists(text(containing: "定型文がありません"), "削除できない")
    }

    func testEmptySnippetCannotBeSaved() {
        launch("keyboard")
        app.buttons["定型文"].tap()
        app.buttons["追加"].tap()
        assertExists(app.buttons["保存"], "保存ボタンが出ない")
        XCTAssertFalse(app.buttons["保存"].isEnabled)
        app.buttons["キャンセル"].tap()
        assertExists(text(containing: "定型文がありません"), "キャンセルで戻らない")
    }

    func testKeyboardLogShowsAndClears() {
        launch("keyboard", environment: ["LOG_LINES": "テストの1行目|⚠️ テストの警告"])
        app.buttons["キーボードのログ"].tap()
        assertExists(text(containing: "テストの1行目"), "ログが出ない")
        assertExists(text(containing: "テストの警告"), "ログが出ない")
        app.buttons["消去"].firstMatch.tap()
        // 確認は、アクションシートか（新しい iOS では）ポップオーバーで出る
        let sheetButton = app.sheets.buttons["消去"]
        if sheetButton.waitForExistence(timeout: 3) {
            sheetButton.tap()
        } else {
            let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "消去"))
            XCTAssertGreaterThan(buttons.count, 1, "消去の確認が出ない")
            buttons.element(boundBy: buttons.count - 1).tap()
        }
        assertExists(text(containing: "記録はまだありません"), "ログが消えない")
    }
}

/// PR のたびに動かす、アプリ本体の画面の基本（スイート smoke）
final class AppSmokeUITests: AppUITestCase {
    func testFortuneMealDraws() {
        launch("fortuneMeal")
        app.buttons["くじを引く"].tap()
        XCTAssertTrue(app.staticTexts["今日のごはんは"].waitForExistence(timeout: 10), "くじの結果が出ない")
    }

    func testKeyboardSettingsOpen() {
        launch("keyboard")
        XCTAssertTrue(app.buttons["定型文"].waitForExistence(timeout: 10), "キーボードの画面が出ない")
        XCTAssertTrue(app.buttons["左"].exists)
    }
}
