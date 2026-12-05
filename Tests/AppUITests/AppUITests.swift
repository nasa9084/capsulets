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

/// The entry point for carrying data over to another device (exporting and importing data)
final class DataTransferUITests: AppUITestCase {
    func testFortuneMealBackupMenuOffersExportAndImport() {
        launch("fortuneMeal")
        assertExists(element("meal-backup"), "「…」のメニューが出ない")
        element("meal-backup").tap()
        assertExists(app.buttons["データを書き出す"], "書き出しがない")
        assertExists(app.buttons["データを読み込む"], "読み込みがない")
    }
}

/// The basics of the app's own screens that run on every PR (suite smoke)
final class AppSmokeUITests: AppUITestCase {
    func testFortuneMealDraws() {
        launch("fortuneMeal")
        app.buttons["くじを引く"].tap()
        XCTAssertTrue(app.staticTexts["今日のごはんは"].waitForExistence(timeout: 10), "くじの結果が出ない")
    }
}

/// Clip notebook. The paste button is not automated (it needs the real clipboard), so clips are seeded with CLIPS_SEED
final class ClipsUITests: AppUITestCase {
    /// `CLIPS_SEED`: JSON array, newest first
    private func launchWithClips(_ json: String) {
        launch("clips", environment: ["CLIPS_SEED": json])
    }

    private let twoClips = #"[{"text":"alpha"},{"text":"beta"}]"#

    func testEmptyStateExplainsHowToSave() {
        launch("clips")
        assertExists(app.staticTexts["クリップがありません"], "空の表示が出ない")
        assertExists(text(containing: "ペースト"), "保存のしかたの説明が出ない")
    }

    func testTapCopiesAndShowsConfirmation() {
        launchWithClips(twoClips)
        assertExists(element("clip-alpha"), "クリップの行が出ない")
        XCTAssertLessThan(element("clip-alpha").frame.minY, element("clip-beta").frame.minY, "新しい順になっていない")
        element("clip-alpha").tap()
        assertExists(app.staticTexts["コピーしました"], "コピーした表示が出ない")
    }

    func testSwipeDeleteRemovesTheClip() {
        launchWithClips(twoClips)
        assertExists(element("clip-alpha"), "クリップの行が出ない")
        swipeToDelete(element("clip-alpha"))
        assertGone(element("clip-alpha"), "削除できない")
        assertExists(element("clip-beta"), "ほかのクリップまで消えた")
        // Still gone after relaunching
        relaunch("clips")
        assertExists(element("clip-beta"), "残ったクリップが保存されていない")
        assertGone(element("clip-alpha"), "削除が保存されていない")
    }

    func testPinMovesTheClipToTheTop() {
        launchWithClips(twoClips)
        assertExists(element("clip-beta"), "クリップの行が出ない")
        element("clip-beta").swipeRight()
        let pin = app.buttons["固定"]
        assertExists(pin, "固定のボタンが出ない")
        pin.tap()
        assertExists(app.staticTexts["固定済み"], "固定済みの見出しが出ない")
        XCTAssertLessThan(element("clip-beta").frame.minY, element("clip-alpha").frame.minY, "固定したクリップが上に出ない")
    }

    func testSearchFiltersTheList() {
        launchWithClips(twoClips)
        let field = app.searchFields.firstMatch
        assertExists(field, "検索欄が出ない")
        field.tap()
        field.typeText("ALP")
        assertGone(element("clip-beta"), "検索で絞られない")
        assertExists(element("clip-alpha"), "一致するクリップが消えた")
    }
}
