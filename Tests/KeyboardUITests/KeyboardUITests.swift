import XCTest

/// A few tests that check only the basics of everyday input and run on every PR (suite smoke)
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

/// Kana input, candidates, and conversion (suite ui)
final class KeyboardKanaUITests: KeyboardUITestCase {
    /// When "あ" is flicked down, lifting the finger over the "た" key below still gives "お"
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

    /// Even if the finger slips a little (6pt), it commits as a tap on the candidate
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

    /// Even if the candidate strip is dragged sideways to scroll, no candidate is selected
    func testHorizontalScrollOnCandidatesDoesNotSelect() {
        launch()
        tapKey("か")
        waitForMarked("か")
        let candidate = element("candidate-1")
        XCTAssertTrue(candidate.waitForExistence(timeout: 15))
        let start = candidate.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: -150, dy: 0)))
        // If it had been selected it would commit and disappear, so after waiting a moment it must still be composing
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
        // Tapping a candidate in the list also commits
        element("panel-candidate-0").tap()
        waitForMarked("")
        waitForExistence("flick-あ")
    }

    /// Shrinking the conversion range with ⇤ and committing commits only that part, and the list stays open and continues converting the rest
    func testRangeShrinkInPanelCommitsOnlyThePrefix() {
        launch()
        typeKanji()
        app.buttons["変換"].tap()
        waitForExistence("range-shrink")
        // ⇤ ⇥ must not be squeezed thin by the horizontally expanding "next candidate" and "commit"
        XCTAssertGreaterThanOrEqual(element("range-shrink").frame.width, 44, "⇤ が細い: \(element("range-shrink").frame)")
        XCTAssertGreaterThanOrEqual(element("range-extend").frame.width, 44, "⇥ が細い: \(element("range-extend").frame)")
        // Shrink to "か". The unconfirmed text becomes the candidate for "か" and the still-hiragana "んじ".
        // Before shrinking, the first candidate for the whole "かんじ" (漢字) is shown, so if it ends in "んじ" it has shrunk.
        // The first candidate for "か" can also be the hiragana "か" (because prediction candidates are not shown while the range is being shrunk)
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
        // Something remains, so the list stays open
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

    /// Shrinking the range with ← while composing and tapping a candidate commits only that part, and the rest stays composing (partial commit)
    func testArrowAndCandidateTapCommitsOnlyThePrefix() {
        launch()
        typeKanji()
        element("cursor-left").tap()
        // Of the candidates for "かん", those not containing "じ" (excluding prediction candidates that include beyond the range, such as "感じ")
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

    /// When sent without committing in LINE and the app empties the field. The next typed characters do not mix with the already-sent text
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

/// The delete key (suite ui)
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
        // It is already at the end of the line, so next it deletes one newline
        flickDelete(dy: -70)
        waitForCommitted("abc⏎de|ghi")
    }

    func testLongPressRepeatsDelete() {
        let text = "abcdefghijklmnopqrstuvwxyz"
        launch(before: text)
        element("delete").press(forDuration: 1.5)
        // Deletion occurs from 0.4 seconds at 0.08-second intervals, so far more than one character is deleted
        XCTAssertTrue(
            wait(for: element("committed"), "label.length <= %d", text.count + 3 - 5),
            "長押しで連続して消えない（実際: \(committed)）"
        )
    }

    /// With sensitivity set to "much duller" (64pt), moving 45pt does not become a line delete and deletes just one character
    func testDullSensitivityNeedsLongerFlick() {
        launch(before: "abc\ndef", settings: ["DELETE_FLICK_DISTANCE": "64"])
        flickDelete(dx: -45)
        waitForCommitted("abc⏎de|")
        flickDelete(dx: -80)
        waitForCommitted("abc⏎|")
    }

    /// With sensitivity set to "sensitive" (16pt), 24pt becomes a line delete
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

/// The switch key and English and numeric flicks (suite ui)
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
        // While shifted, the key's characters are uppercase
        waitForExistence("flick-A")
        tapKey("A")
        waitForCommitted("A|")
        // Typing one character resets the shift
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

    /// Typing a name in English after ":" (on the numbers page) shows matching emoji as candidates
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

/// QWERTY (suite ui)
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
        // A "." after completion goes in after removing the space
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
        // When the page changes to symbols, the key that switches pages becomes "123"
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

/// Snippets from long-pressing the globe key (suite ui)
final class KeyboardSnippetUITests: KeyboardUITestCase {
    /// Long-press the globe key, slide the finger, and release. dy is the vertical movement from the center of the globe key
    private func slideFromGlobe(dy: CGFloat) {
        let start = element("globe").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 160, dy: dy)),
            withVelocity: 300, thenHoldForDuration: 0.3
        )
    }

    /// The list is bottom-aligned. At the same height as the globe key is the bottom (last) snippet
    func testSlideRightSelectsBottomSnippet() {
        launch(settings: ["SNIPPETS": "おはよう|ありがとう"])
        slideFromGlobe(dy: 0)
        waitForCommitted("ありがとう|")
        // It is a long press, so the layout does not switch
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

    /// Releasing over the globe key enters nothing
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

/// Clipboard (suite ui)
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

/// Width and placement on a wide screen (the inner screen of the iPhone Duo) (suite ui)
final class KeyboardWideLayoutUITests: KeyboardUITestCase {
    /// The test app shrinks a keyboard of HOST_WIDTH width to the screen width
    private let hostWidth: CGFloat = 620

    /// The area where the keyboard is placed, and the left and right edges of the area where the keys are laid out (screen coordinates)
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
        // A keyboard narrowed to 440pt (4pt margins on each side) is at the offset position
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

    /// At widths of 600pt or less, it fills the whole placed area regardless of the placement setting
    func testNarrowScreenIgnoresAlignment() {
        launch(settings: ["HOST_WIDTH": "400", "WIDE_ALIGNMENT": "trailing"])
        let (area, left, right, description) = measure()
        let scale = area.width / 400
        XCTAssertEqual(left - area.minX, 4 * scale, accuracy: 2, description)
        XCTAssertEqual(area.maxX - right, 4 * scale, accuracy: 2, description)
    }
}
