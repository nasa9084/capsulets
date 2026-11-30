import XCTest

/// PR のたびに動かす、ふだんの入力の基本だけを確かめる少数のテスト（スイート smoke）
final class KeyboardSmokeUITests: KeyboardUITestCase {
    func testTapTypesCenterCharacter() {
        launch()
        tapKey("あ")
        waitForMarked("あ")
    }

    func testFlickTypesEachDirection() {
        launch()
        flick("flick-あ", dx: -40)
        flick("flick-あ", dy: -40)
        flick("flick-あ", dx: 40)
        flick("flick-あ", dy: 40)
        waitForMarked("いうえお")
    }

    func testTappingCandidateCommits() {
        launch()
        typeKana("あい")
        waitForMarked("あい")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15))
        candidate.tap()
        waitForMarked("")
        XCTAssertNotEqual(committed, "|")
    }

    func testConfirmKeyCommitsKana() {
        launch()
        tapKey("あ")
        waitForMarked("あ")
        app.buttons["確定"].tap()
        waitForCommitted("あ|")
    }

    func testConvertKeyOpensPanelAndConfirmCommits() {
        launch()
        typeKanji()
        app.buttons["変換"].tap()
        waitForExistence("panel-candidate-0")
        XCTAssertTrue(wait(for: element("marked"), "label != %@", "M:かんじ"), "変換しても候補が選ばれない")
        app.buttons["確定"].tap()
        waitForMarked("")
        waitForExistence("flick-あ")
        XCTAssertNotEqual(committed, "|")
    }

    func testDeleteTapDeletesOneCharacter() {
        launch(before: "abc")
        element("delete").tap()
        waitForCommitted("ab|")
    }
}

/// かなの入力・候補・変換（スイート ui）
final class KeyboardKanaUITests: KeyboardUITestCase {
    /// 「あ」を下にフリックしたとき、下の「た」のキーの上で指を離しても「お」になる
    func testFlickDownOverTheKeyBelowStillTypesO() {
        launch()
        flick("flick-あ", dy: 60)
        waitForMarked("お")
    }

    func testDakutenKeyCycles() {
        launch()
        tapKey("は")
        app.buttons["゛゜小"].tap()
        waitForMarked("ば")
        app.buttons["゛゜小"].tap()
        waitForMarked("ぱ")
        app.buttons["゛゜小"].tap()
        waitForMarked("は")
    }

    /// 指が少し（6pt）すべっても、候補のタップとして確定する
    func testCandidateTapWithSmallDriftStillCommits() {
        launch()
        tapKey("あ")
        waitForMarked("あ")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15))
        let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 6, dy: 3)))
        waitForMarked("")
        XCTAssertNotEqual(committed, "|")
    }

    /// 候補の欄を横になぞってスクロールしても、候補は選ばれない
    func testHorizontalScrollOnCandidatesDoesNotSelect() {
        launch()
        tapKey("か")
        waitForMarked("か")
        let candidate = element("candidate-1")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15))
        let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -150, dy: 0)))
        // 選ばれていたら確定して消えるので、少し待ってもまだ入力中であること
        XCTAssertFalse(wait(for: element("marked"), "label != %@", "M:か", timeout: 1.5), "なぞっただけで候補が選ばれた")
        XCTAssertEqual(committed, "|")
    }

    func testNextCandidateChangesSelection() {
        launch()
        typeKanji()
        app.buttons["変換"].tap()
        waitForExistence("panel-candidate-1")
        XCTAssertTrue(wait(for: element("marked"), "label != %@", "M:かんじ"))
        let first = marked
        app.buttons["次候補"].tap()
        XCTAssertTrue(wait(for: element("marked"), "label != %@", "M:\(first)"), "次候補で選び直されない")
        // 一覧の候補をタップしても確定する
        element("panel-candidate-0").tap()
        waitForMarked("")
        waitForExistence("flick-あ")
    }

    /// ⇤ で変換する範囲を縮めて確定すると、その部分だけ確定し、一覧は開いたまま残りの変換に続く
    func testRangeShrinkInPanelCommitsOnlyThePrefix() {
        launch()
        typeKanji()
        app.buttons["変換"].tap()
        waitForExistence("range-shrink")
        // ⇤ ⇥ が、横に広がる「次候補」「確定」に押されて細くなっていないこと
        XCTAssertGreaterThanOrEqual(element("range-shrink").frame.width, 44, "⇤ が細い: \(element("range-shrink").frame)")
        XCTAssertGreaterThanOrEqual(element("range-extend").frame.width, 44, "⇥ が細い: \(element("range-extend").frame)")
        // 「か」まで縮める。未確定の文字は「か」の候補と、ひらがなのままの「んじ」になる。
        // 縮める前は「かんじ」全体の先頭の候補（漢字）が出ているので、「んじ」で終わっていれば縮んでいる。
        // 「か」の先頭の候補はひらがなの「か」のこともある（範囲を縮めている間は予測の候補を出さないため）
        XCTAssertFalse(marked.hasSuffix("んじ"), "縮める前から「んじ」で終わっている: \(marked)")
        element("range-shrink").tap()
        element("range-shrink").tap()
        XCTAssertTrue(
            wait(for: element("marked"), "label ENDSWITH %@", "んじ"),
            "範囲が「か」に縮まらない（実際: \(marked)）"
        )
        app.buttons["確定"].tap()
        XCTAssertTrue(wait(for: element("committed"), "label != %@", "C:|"), "範囲の部分が確定されない")
        let prefix = String(committed.dropLast())
        // 残りがあるので、一覧は開いたまま
        XCTAssertTrue(
            element("panel-candidate-0").waitForExistence(timeout: 15),
            "残りの変換に続かない（確定: \(committed)、未確定: \(marked)）"
        )
        XCTAssertFalse(marked.isEmpty, "残りが消えた（確定: \(committed)）")
        app.buttons["確定"].tap()
        waitForMarked("")
        XCTAssertTrue(committed.hasPrefix(prefix), "前に確定した部分が消えた: \(committed)")
        XCTAssertGreaterThan(committed.count - 1, prefix.count, "残りが確定されない: \(committed)")
    }

    func testClosingPanelReturnsToKeysWithKana() {
        launch()
        typeKanji()
        app.buttons["変換"].tap()
        waitForExistence("panel-close")
        element("panel-close").tap()
        waitForExistence("flick-あ")
        waitForMarked("かんじ")
    }

    /// 入力中の ← で範囲を縮めて候補をタップすると、その部分だけ確定し、残りは入力中のまま（部分確定）
    func testArrowAndCandidateTapCommitsOnlyThePrefix() {
        launch()
        typeKanji()
        element("cursor-left").tap()
        // 「かん」の候補のうち、「じ」を含まないもの（「感じ」のような、範囲の外まで含む予測の候補は除く）
        let candidate = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'candidate-' AND NOT (label CONTAINS 'じ')"))
            .firstMatch
        XCTAssertTrue(candidate.waitForExistence(timeout: 15), "「かん」の候補が出ない")
        let text = candidate.label
        candidate.tap()
        waitForMarked("じ")
        waitForCommitted("\(text)|")
        app.buttons["確定"].tap()
        waitForCommitted("\(text)じ|")
        waitForMarked("")
    }

    func testArrowsMoveCursorWhenNotComposing() {
        launch(before: "ab")
        element("cursor-left").tap()
        waitForCommitted("a|b")
        element("cursor-right").tap()
        waitForCommitted("ab|")
    }

    func testEnterAndSpaceWhenNotComposing() {
        launch(before: "a")
        app.buttons["空白"].tap()
        waitForCommitted("a |")
        app.buttons["改行"].tap()
        waitForCommitted("a ⏎|")
    }

    func testDismissKeyCommitsComposingText() {
        launch()
        tapKey("あ")
        waitForMarked("あ")
        element("dismiss").tap()
        waitForCommitted("あ|")
        waitForMarked("")
    }

    /// LINE で未確定のまま送信して、アプリが欄を空にしたとき。次に打った文字に送信済みの文字が混ざらない
    func testHostClearingFieldDiscardsComposition() {
        launch()
        typeKana("あい")
        waitForMarked("あい")
        element("host-clear").tap()
        waitForMarked("")
        tapKey("か")
        waitForMarked("か")
        app.buttons["確定"].tap()
        waitForCommitted("か|")
    }
}

/// 削除キー（スイート ui）
final class KeyboardDeleteUITests: KeyboardUITestCase {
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

    func testLongPressRepeatsDelete() {
        let text = "abcdefghijklmnopqrstuvwxyz"
        launch(before: text)
        element("delete").press(forDuration: 1.5)
        // 0.4 秒後から 0.08 秒おきに消えるので、1 文字よりずっと多く消える
        XCTAssertTrue(
            wait(for: element("committed"), "label.length <= %d", text.count + 3 - 5),
            "長押しで連続して消えない（実際: \(committed)）"
        )
    }

    /// 感度を「かなり鈍め」（64pt）にすると、45pt 動かしても行削除にならず 1 文字だけ消える
    func testDullSensitivityNeedsLongerFlick() {
        launch(before: "abc\ndef", settings: ["DELETE_FLICK_DISTANCE": "64"])
        flickDelete(dx: -45)
        waitForCommitted("abc⏎de|")
        flickDelete(dx: -80)
        waitForCommitted("abc⏎|")
    }

    /// 感度を「敏感」（16pt）にすると、24pt で行削除になる
    func testSensitiveSettingDeletesLineWithShortFlick() {
        launch(before: "abc\ndef", settings: ["DELETE_FLICK_DISTANCE": "16"])
        flickDelete(dx: -24)
        waitForCommitted("abc⏎|")
    }

    func testDeleteWhileComposingRemovesComposingCharacter() {
        launch(before: "x")
        typeKana("あい")
        waitForMarked("あい")
        element("delete").tap()
        waitForMarked("あ")
        waitForCommitted("x|")
    }
}

/// 切り替えキー・英語と数字のフリック（スイート ui）
final class KeyboardModeUITests: KeyboardUITestCase {
    func testModeKeyCyclesKanaEnglishNumber() {
        launch()
        app.buttons["ABC"].tap()
        waitForExistence("flick-a")
        app.buttons["☆123"].tap()
        waitForExistence("flick-1")
        app.buttons["あいう"].tap()
        waitForExistence("flick-あ")
    }

    func testEnglishFlicksAndSingleShift() {
        launch()
        app.buttons["ABC"].tap()
        waitForExistence("flick-a")
        element("shift").tap()
        // シフト中は、キーの文字が大文字になる
        waitForExistence("flick-A")
        tapKey("A")
        waitForCommitted("A|")
        // 1 文字打つとシフトが戻る
        waitForExistence("flick-a")
        flick("flick-a", dx: -40)
        flick("flick-a", dy: -40)
        waitForCommitted("Abc|")
    }

    func testEnglishCapsLock() {
        launch()
        app.buttons["ABC"].tap()
        waitForExistence("flick-a")
        element("shift").tap()
        element("shift").tap()
        waitForExistence("flick-A")
        tapKey("A")
        waitForCommitted("A|")
        tapKey("A")
        waitForCommitted("AA|")
        element("shift").tap()
        waitForExistence("flick-a")
        tapKey("a")
        waitForCommitted("AAa|")
    }

    func testNumberSymbolFlicks() {
        launch()
        app.buttons["ABC"].tap()
        app.buttons["☆123"].tap()
        waitForExistence("flick-1")
        tapKey("1")
        flick("flick-1", dx: -40)
        flick("flick-1", dy: -40)
        flick("flick-1", dx: 40)
        flick("flick-0", dx: -40)
        waitForCommitted("1☆♪→〜|")
    }

    /// 「:」（数字のページ）のあとに英語で名前を打つと、合う絵文字が候補に出る
    func testEmojiNameCompletionInFlick() {
        launch()
        app.buttons["ABC"].tap()
        app.buttons["☆123"].tap()
        waitForExistence("flick-7")
        flick("flick-7", dx: 40)
        waitForCommitted(":|")
        app.buttons["あいう"].tap()
        app.buttons["ABC"].tap()
        waitForExistence("flick-t")
        tapKey("t")
        flick("flick-g", dx: -40)
        flick("flick-g", dy: -40)
        waitForCommitted(":thi|")
        tapEmojiCandidate("🤔")
        waitForCommitted("🤔|")
    }
}

/// QWERTY（スイート ui）
final class KeyboardQwertyUITests: KeyboardUITestCase {
    private func launchQwerty(before: String = "") {
        launch(before: before, settings: ["LAYOUT": "qwerty"], waitFor: "key-q")
    }

    func testGlobeTapTogglesLayout() {
        launch()
        element("globe").tap()
        waitForExistence("key-q")
        element("globe").tap()
        waitForExistence("flick-あ")
    }

    func testTypingLettersAndTappingCompletion() {
        launchQwerty()
        element("key-h").tap()
        element("key-e").tap()
        element("key-l").tap()
        waitForCommitted("hel|")
        let candidate = element("candidate-0")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15), "補完が出ない")
        let word = candidate.label
        candidate.tap()
        waitForCommitted("\(word) |")
        // 補完のあとの「.」は、空白を取り除いてから入る
        element("flick-.").tap()
        waitForCommitted("\(word).|")
    }

    func testShiftUppercasesOneLetter() {
        launchQwerty()
        element("shift").tap()
        waitForExistence("key-H")
        element("key-H").tap()
        waitForExistence("key-i")
        element("key-i").tap()
        waitForCommitted("Hi|")
    }

    func testPeriodKeyFlicks() {
        launchQwerty()
        flick("flick-.", dx: -40)
        flick("flick-.", dy: -40)
        flick("flick-.", dy: 40)
        waitForCommitted(",:;|")
    }

    func testEmojiNameCompletion() {
        launchQwerty()
        flick("flick-.", dy: -40)
        element("key-t").tap()
        element("key-h").tap()
        element("key-i").tap()
        waitForCommitted(":thi|")
        tapEmojiCandidate("🤔")
        waitForCommitted("🤔|")
    }

    func testNumberAndSymbolPages() {
        launchQwerty()
        app.buttons["123"].tap()
        waitForExistence("key-1")
        element("key-1").tap()
        waitForCommitted("1|")
        app.buttons["#+="].tap()
        // 記号のページに変わると、ページを切り替えるキーが「123」になる
        XCTAssertTrue(app.buttons["123"].waitForExistence(timeout: 15), "記号のページに変わらない")
        waitForExistence("key-[")
        element("key-[").tap()
        waitForCommitted("1[|")
        app.buttons["ABC"].tap()
        waitForExistence("key-q")
    }

    func testEmojiPickerInsertsAndCloses() {
        launchQwerty()
        app.buttons["123"].tap()
        waitForExistence("emoji-open")
        element("emoji-open").tap()
        XCTAssertTrue(app.buttons["戻る"].waitForExistence(timeout: 15), "絵文字の一覧が出ない")
        let emoji = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'emoji-'")).firstMatch
        XCTAssertTrue(emoji.waitForExistence(timeout: 15))
        let text = String(emoji.identifier.dropFirst("emoji-".count))
        emoji.tap()
        waitForCommitted("\(text)|")
        app.buttons["戻る"].tap()
        waitForExistence("key-1")
    }

    func testReturnKeyInsertsNewline() {
        launchQwerty(before: "a")
        element("return").tap()
        waitForCommitted("a⏎|")
        app.buttons["space"].tap()
        waitForCommitted("a⏎ |")
    }
}

/// 地球儀キーの長押しの定型文（スイート ui）
final class KeyboardSnippetUITests: KeyboardUITestCase {
    /// 地球儀キーを長押しし、指をすべらせて離す。dy は地球儀キーの中心からの縦の移動
    private func slideFromGlobe(dy: CGFloat) {
        let start = element("globe").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 160, dy: dy)),
            withVelocity: 300, thenHoldForDuration: 0.3
        )
    }

    /// リストは下ぞろえ。地球儀キーと同じ高さには、いちばん下（最後）の定型文がある
    func testSlideRightSelectsBottomSnippet() {
        launch(settings: ["SNIPPETS": "おはよう|ありがとう"])
        slideFromGlobe(dy: 0)
        waitForCommitted("ありがとう|")
        // 長押しなので、配列は切り替わらない
        XCTAssertTrue(element("flick-あ").exists)
    }

    func testSlideUpSelectsUpperSnippet() {
        launch(settings: ["SNIPPETS": "おはよう|ありがとう"])
        slideFromGlobe(dy: -38)
        waitForCommitted("おはよう|")
    }

    func testSnippetWithNewlineAndComposingText() {
        launch(settings: ["SNIPPETS": "1行目⏎2行目"])
        tapKey("あ")
        waitForMarked("あ")
        slideFromGlobe(dy: 0)
        waitForCommitted("あ1行目⏎2行目|")
        waitForMarked("")
    }

    /// 地球儀キーの上で離すと、何も入らない
    func testReleasingOnGlobeInsertsNothing() {
        launch(settings: ["SNIPPETS": "おはよう"])
        let start = element("globe").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.8)
        XCTAssertFalse(wait(for: element("committed"), "label != %@", "C:|", timeout: 1))
        XCTAssertTrue(element("flick-あ").exists, "長押しで配列が切り替わった")
    }

    func testQwertyGlobeLongPressAlsoOpensSnippets() {
        launch(settings: ["SNIPPETS": "おはよう", "LAYOUT": "qwerty"], waitFor: "key-q")
        slideFromGlobe(dy: 0)
        waitForCommitted("おはよう|")
    }
}

/// クリップボード（スイート ui）
final class KeyboardClipboardUITests: KeyboardUITestCase {
    func testClipboardButtonTypesClipboardText() {
        launch(before: "前", clipboard: "コピーした文字")
        let button = element("candidate-clipboard")
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        waitForCommitted("前コピーした文字|")
    }

    func testClipboardButtonIsHiddenWhileComposing() {
        launch(clipboard: "コピーした文字")
        XCTAssertTrue(element("candidate-clipboard").waitForExistence(timeout: 15))
        tapKey("あ")
        waitForMarked("あ")
        XCTAssertFalse(element("candidate-clipboard").exists)
    }
}

/// 広い画面（iPhone Duo の内側の画面）での幅と寄せる位置（スイート ui）
final class KeyboardWideLayoutUITests: KeyboardUITestCase {
    /// テスト用アプリは、HOST_WIDTH の幅のキーボードを画面の幅に縮めて出す
    private let hostWidth: CGFloat = 620

    /// キーボードを置いた範囲と、キーが並ぶ範囲の左端・右端（画面の座標）
    private func measure() -> (area: CGRect, left: CGFloat, right: CGFloat, description: String) {
        let area = element("keyboard-area").frame
        let left = element("dismiss").frame.minX
        let right = element("delete").frame.maxX
        let description = "範囲 \(area)、キーの左端 \(left)、右端 \(right)、画面 \(app.windows.firstMatch.frame)"
        return (area, left, right, description)
    }

    private func check(_ alignment: String, offset: CGFloat, file: StaticString = #filePath, line: UInt = #line) {
        launch(settings: ["HOST_WIDTH": "\(Int(hostWidth))", "WIDE_ALIGNMENT": alignment])
        let (area, left, right, description) = measure()
        let scale = area.width / hostWidth
        // 440pt に狭めたキーボード（左右に 4pt の余白）が、offset の位置にある
        XCTAssertEqual(right - left, (440 - 8) * scale, accuracy: 3, "幅が狭まっていない: \(description)", file: file, line: line)
        XCTAssertEqual(left - area.minX, (offset + 4) * scale, accuracy: 3, "寄せる位置が違う: \(description)", file: file, line: line)
    }

    func testLeading() {
        check("leading", offset: 0)
    }

    func testCenter() {
        check("center", offset: (620 - 440) / 2)
    }

    func testTrailing() {
        check("trailing", offset: 620 - 440)
    }

    /// 600pt 以下の幅では、寄せる位置の設定に関係なく、置いた範囲いっぱいに出す
    func testNarrowScreenIgnoresAlignment() {
        launch(settings: ["HOST_WIDTH": "400", "WIDE_ALIGNMENT": "trailing"])
        let (area, left, right, description) = measure()
        let scale = area.width / 400
        XCTAssertEqual(left - area.minX, 4 * scale, accuracy: 2, description)
        XCTAssertEqual(area.maxX - right, 4 * scale, accuracy: 2, description)
    }
}
