import XCTest

/// The base for tests that operate the app's own screens. On every launch, data saved by the previous test is erased
class AppUITestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    /// keepData: keep what was saved by the previous launch (to check that it was saved)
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

    func assertExists(_ element: XCUIElement, _ message: String, timeout: TimeInterval = 15, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), message, file: file, line: line)
    }

    func assertGone(_ element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [expectation], timeout: 15), .completed, message, file: file, line: line)
    }

    /// Swipe a row left to delete it (the button's name depends on the device language)
    func swipeToDelete(_ row: XCUIElement) {
        row.swipeLeft()
        let button = app.buttons.matching(NSPredicate(format: "label IN %@", ["Delete", "削除"])).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 15), "削除ボタンが出ない")
        button.tap()
    }
}

/// Gohan Kuji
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
        // Still there after relaunching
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

    /// The default order is by name (gojuon order of the readings). Switching to order of addition lists them in the order saved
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

    /// Registering a shop shows a directions button in the result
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

/// The entry point for carrying over to another app (exporting and importing data)
final class DataTransferUITests: AppUITestCase {
    func testFortuneMealBackupMenuOffersExportAndImport() {
        launch("fortuneMeal")
        assertExists(element("meal-backup"), "「…」のメニューが出ない")
        element("meal-backup").tap()
        assertExists(app.buttons["データを書き出す"], "書き出しがない")
        assertExists(app.buttons["データを読み込む"], "読み込みがない")
    }

    func testKeyboardScreenShowsDataTransferSection() {
        launch("keyboard")
        assertExists(app.buttons["定型文"], "キーボードの画面が出ない")
        let header = app.staticTexts["データの引き継ぎ"]
        // It is near the bottom of the screen, so scroll until it appears
        for _ in 0..<6 where !(header.exists && header.isHittable) {
            app.swipeUp()
        }
        assertExists(header, "「データの引き継ぎ」の欄が出ない")
        assertExists(app.buttons["データを書き出す"], "書き出しがない")
        assertExists(app.buttons["データを読み込む"], "読み込みがない")
    }
}

/// The keyboard's settings, snippets, and log screen
final class KeyboardSettingsUITests: AppUITestCase {
    func testSettingsAreSaved() {
        launch("keyboard")
        assertExists(app.buttons["左"], "広い画面での位置が出ない")
        app.buttons["左"].tap()

        // The Pickers for the colors and the line-delete flick sensitivity show their choices differently depending on the iOS version and cannot be operated reliably,
        // so how they are saved is checked in a unit test (SharedKeyboardSettingsTests). Here we only check that they appear on screen
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "キーボードの色")).firstMatch.exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "行削除フリックの感度")).firstMatch.exists)

        relaunch("keyboard")
        assertExists(app.buttons["左"], "設定の画面が出ない")
        // Still there after relaunching
        XCTAssertTrue(app.buttons["左"].isSelected, "広い画面での位置が保存されていない")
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

        // Edit
        row.tap()
        assertExists(app.textViews.firstMatch, "編集の入力欄が出ない")
        app.textViews.firstMatch.typeText(" again")
        app.buttons["保存"].tap()
        let edited = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "again")).firstMatch
        assertExists(edited, "編集した定型文が出ない")

        // Still there after relaunching (the keyboard reads what is saved here)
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
        // The confirmation appears as an action sheet or (on newer iOS) a popover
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

/// The user dictionary (registering words) and the operation to clear conversion learning
final class UserDictionaryUITests: AppUITestCase {
    /// Scroll the screen up until it appears (the settings screen is tall)
    private func scrollTo(_ target: XCUIElement) {
        for _ in 0..<8 where !(target.exists && target.isHittable) {
            app.swipeUp()
        }
    }

    /// Open "Register words" from the settings screen
    private func openDictionary() {
        let link = element("user-dictionary")
        // Rows below the fold are not in the accessibility tree yet, so scroll first and then wait
        assertExists(app.navigationBars.firstMatch, "キーボードの画面が出ない")
        scrollTo(link)
        assertExists(link, "「単語の登録」が出ない")
        link.tap()
        assertExists(app.navigationBars["単語の登録"], "単語の登録の画面が開かない")
    }

    private func launchDictionary(words: String? = nil) {
        launch("keyboard", environment: words.map { ["USER_DICTIONARY": $0] } ?? [:])
        openDictionary()
    }

    private func row(_ index: Int) -> XCUIElement {
        element("user-dictionary-row-\(index)")
    }

    private func emptyMessage() -> XCUIElement {
        text(containing: "登録した単語はありません")
    }

    /// Erase everything in the text field and enter new text
    private func replaceText(_ field: XCUIElement, with newText: String) {
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap()
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + newText)
    }

    private func fill(word: String, reading: String) {
        let wordField = app.textFields["user-dictionary-word"]
        assertExists(wordField, "単語の入力欄が出ない")
        wordField.tap()
        wordField.typeText(word)
        let readingField = app.textFields["user-dictionary-reading"]
        readingField.tap()
        readingField.typeText(reading)
    }

    func testAddWordIsSavedAndShown() {
        launchDictionary()
        assertExists(emptyMessage(), "空のときの案内が出ない")
        element("user-dictionary-add").tap()
        assertExists(app.navigationBars["単語を追加"], "追加の画面が出ない")
        // It cannot be saved when nothing is entered
        XCTAssertFalse(element("user-dictionary-save").isEnabled)
        fill(word: "Sapporo", reading: "さっぽろ")
        XCTAssertTrue(element("user-dictionary-save").isEnabled)
        element("user-dictionary-save").tap()
        assertExists(row(0), "追加した単語が出ない")
        XCTAssertTrue(row(0).label.contains("Sapporo"), "単語が違う: \(row(0).label)")
        XCTAssertTrue(row(0).label.contains("さっぽろ"), "よみが違う: \(row(0).label)")
        assertGone(emptyMessage(), "空の案内が消えない")
        // Still there after relaunching (the keyboard reads what is saved here)
        relaunch("keyboard")
        openDictionary()
        assertExists(row(0), "単語が保存されていない")
        XCTAssertTrue(row(0).label.contains("Sapporo"))
    }

    func testKatakanaReadingIsShownAsHiragana() {
        launchDictionary()
        element("user-dictionary-add").tap()
        fill(word: "Sapporo", reading: "サッポロ")
        element("user-dictionary-save").tap()
        assertExists(row(0), "追加した単語が出ない")
        XCTAssertTrue(row(0).label.contains("さっぽろ"), "ひらがなに直っていない: \(row(0).label)")
    }

    func testReadingWithLettersIsRejected() {
        launchDictionary()
        element("user-dictionary-add").tap()
        fill(word: "Sapporo", reading: "sapporo")
        element("user-dictionary-save").tap()
        let error = element("user-dictionary-error")
        assertExists(error, "読みの間違いが知らされない")
        XCTAssertTrue(error.label.contains("ひらがな"), "文言が違う: \(error.label)")
        // The screen stays open. Entering it again makes the notice disappear
        XCTAssertTrue(app.navigationBars["単語を追加"].exists)
        app.buttons["キャンセル"].tap()
        assertExists(emptyMessage(), "キャンセルしても登録されてしまった")
    }

    func testDuplicateIsRejected() {
        launchDictionary(words: "Sapporo=さっぽろ")
        assertExists(row(0), "最初の単語が出ない")
        element("user-dictionary-add").tap()
        fill(word: "Sapporo", reading: "さっぽろ")
        element("user-dictionary-save").tap()
        assertExists(text(containing: "もう登録されています"), "重複が知らされない")
        app.buttons["キャンセル"].tap()
        assertExists(row(0), "一覧に戻らない")
        XCTAssertFalse(row(1).exists, "重複した単語が足されている")
    }

    func testEditWord() {
        launchDictionary(words: "Sapporo=さっぽろ|Hakodate=はこだて")
        assertExists(row(1), "単語が出ない")
        row(0).tap()
        assertExists(app.navigationBars["単語を編集"], "編集の画面が出ない")
        let wordField = app.textFields["user-dictionary-word"]
        assertExists(wordField, "単語の入力欄が出ない")
        XCTAssertEqual(wordField.value as? String, "Sapporo", "今の単語が入っていない")
        XCTAssertEqual(app.textFields["user-dictionary-reading"].value as? String, "さっぽろ", "今のよみが入っていない")
        replaceText(wordField, with: "Sapporo2")
        element("user-dictionary-save").tap()
        assertGone(app.navigationBars["単語を編集"], "保存しても閉じない")
        XCTAssertTrue(row(0).label.contains("Sapporo2"), "編集が反映されない: \(row(0).label)")
        XCTAssertTrue(row(1).label.contains("Hakodate"), "ほかの単語が変わった: \(row(1).label)")
        XCTAssertFalse(row(2).exists, "編集で単語が増えた")
        // Still there after relaunching
        relaunch("keyboard")
        openDictionary()
        assertExists(row(0), "単語が保存されていない")
        XCTAssertTrue(row(0).label.contains("Sapporo2"))
    }

    func testEditCanBeCancelled() {
        launchDictionary(words: "Sapporo=さっぽろ")
        assertExists(row(0), "単語が出ない")
        row(0).tap()
        let wordField = app.textFields["user-dictionary-word"]
        assertExists(wordField, "編集の画面が出ない")
        replaceText(wordField, with: "Changed")
        app.buttons["キャンセル"].tap()
        assertGone(app.navigationBars["単語を編集"], "キャンセルで閉じない")
        XCTAssertTrue(row(0).label.contains("Sapporo"), "キャンセルしたのに変わった: \(row(0).label)")
    }

    func testDeleteWord() {
        launchDictionary(words: "Alpha=あ|Bravo=び")
        assertExists(row(1), "単語が出ない")
        swipeToDelete(row(0))
        assertGone(row(1), "削除できない")
        XCTAssertTrue(row(0).label.contains("Bravo"), "残る単語が違う: \(row(0).label)")
        // Still gone after relaunching
        relaunch("keyboard")
        openDictionary()
        assertExists(row(0), "単語が出ない")
        XCTAssertTrue(row(0).label.contains("Bravo"))
        XCTAssertFalse(row(1).exists, "削除が保存されていない")
        swipeToDelete(row(0))
        assertExists(emptyMessage(), "全部消しても空の案内が出ない")
    }

    // MARK: - Clearing conversion learning

    private func tapLearningReset() {
        let button = element("learning-reset")
        assertExists(app.navigationBars.firstMatch, "キーボードの画面が出ない")
        scrollTo(button)
        assertExists(button, "「変換の学習を消す」が出ない")
        button.tap()
        assertExists(app.staticTexts["変換の学習を消しますか？"], "確認が出ない")
    }

    func testLearningResetCancelDoesNothing() {
        launch("keyboard")
        XCTAssertFalse(element("learning-reset-status").exists, "最初から「消えます」と出ている")
        tapLearningReset()
        // On iPhone the dialog is an action sheet with a cancel button; in a popover (newer iOS) there is none,
        // and tapping outside the popover closes it
        let cancel = app.buttons["キャンセル"]
        if cancel.waitForExistence(timeout: 3) {
            cancel.tap()
        } else {
            let dismiss = app.otherElements["PopoverDismissRegion"]
            if dismiss.waitForExistence(timeout: 3) {
                dismiss.tap()
            } else {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.02)).tap()
            }
        }
        assertGone(app.staticTexts["変換の学習を消しますか？"], "キャンセルで確認が閉じない")
        XCTAssertFalse(element("learning-reset-status").exists, "キャンセルしたのに頼んだことになっている")
        // Even after relaunching, the request marker has not been written
        relaunch("keyboard")
        assertExists(app.navigationBars.firstMatch, "画面が出ない")
        scrollTo(element("learning-reset"))
        assertExists(element("learning-reset"), "「変換の学習を消す」が出ない")
        XCTAssertFalse(element("learning-reset-status").exists, "キャンセルしたのに印が書かれた")
    }

    func testLearningResetWritesMarkAndKeepsWords() {
        launch("keyboard", environment: ["USER_DICTIONARY": "Sapporo=さっぽろ"])
        tapLearningReset()
        element("learning-reset-confirm").tap()
        let status = element("learning-reset-status")
        assertExists(status, "頼んだあとの案内が出ない")
        XCTAssertTrue(status.label.contains("次にキーボードを開いたときに消えます"), "案内が違う: \(status.label)")
        // Even after relaunching, the request marker remains (the keyboard reads it the next time it appears)
        relaunch("keyboard")
        assertExists(app.navigationBars.firstMatch, "画面が出ない")
        scrollTo(element("learning-reset"))
        assertExists(element("learning-reset"), "「変換の学習を消す」が出ない")
        assertExists(element("learning-reset-status"), "頼んだ印が書かれていない")
        // Registered words are not erased
        openDictionary()
        assertExists(row(0), "学習を消したら単語まで消えた")
    }
}

/// The basics of the app's own screens that run on every PR (suite smoke)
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
