import SwiftUI
import XCTest
@testable import KeyboardTestHost

/// The switch key (Japanese → English → Numbers) and the globe key (flick ⇄ QWERTY)
final class ModeSwitchTests: KeyboardStateTestCase {
    func testFlickCyclesKanaEnglishNumber() {
        XCTAssertEqual(state.tab, .kana)
        XCTAssertEqual(state.nextTab.title, "ABC")
        state.switchTab()
        XCTAssertEqual(state.tab, .english)
        XCTAssertEqual(state.nextTab.title, "☆123")
        state.switchTab()
        XCTAssertEqual(state.tab, .number)
        XCTAssertEqual(state.nextTab.title, "あいう")
        state.switchTab()
        XCTAssertEqual(state.tab, .kana)
    }

    func testSwitchTabCommitsComposingText() {
        type("あ")
        state.switchTab()
        XCTAssertEqual(proxy.committed, "あ")
        XCTAssertFalse(state.isComposing)
    }

    func testToggleLayoutGoesToQwertyEnglishAndIsRemembered() {
        state.toggleLayout()
        XCTAssertEqual(state.layout, .qwerty)
        XCTAssertEqual(state.tab, .english)
        // The next keyboard opened also starts in QWERTY (English)
        let next = KeyboardState()
        XCTAssertEqual(next.layout, .qwerty)
        XCTAssertEqual(next.tab, .english)
        state.toggleLayout()
        XCTAssertEqual(state.layout, .flick)
        XCTAssertEqual(state.tab, .kana)
        XCTAssertEqual(KeyboardState().layout, .flick)
    }

    func testQwertyHasNoKanaTab() {
        state.toggleLayout()
        state.switchTab()
        XCTAssertEqual(state.tab, .number)
        state.switchTab()
        XCTAssertEqual(state.tab, .english)
    }

    func testToggleLayoutCommitsComposingText() {
        type("か")
        state.toggleLayout()
        XCTAssertEqual(proxy.committed, "か")
    }

    func testSymbolPageTogglesAndResetsOnTabSwitch() {
        state.toggleLayout()
        state.switchTab()
        XCTAssertEqual(state.symbolPage, 0)
        state.toggleSymbolPage()
        XCTAssertEqual(state.symbolPage, 1)
        state.toggleSymbolPage()
        XCTAssertEqual(state.symbolPage, 0)
        state.toggleSymbolPage()
        state.switchTab()
        state.switchTab()
        XCTAssertEqual(state.symbolPage, 0)
    }

    func testDismissKeyCommitsComposingText() {
        type("あ")
        state.dismissKeyboard()
        XCTAssertEqual(proxy.committed, "あ")
        XCTAssertFalse(state.isComposing)
    }
}

/// Shift (capitalize only one character / stay capitalized)
final class ShiftTests: KeyboardStateTestCase {
    func testShiftCycles() {
        XCTAssertEqual(state.shift, .off)
        state.toggleShift()
        XCTAssertEqual(state.shift, .once)
        state.toggleShift()
        XCTAssertEqual(state.shift, .locked)
        state.toggleShift()
        XCTAssertEqual(state.shift, .off)
    }

    func testFlickEnglishSingleShiftReleasesAfterOneLetter() {
        state.switchTab()
        state.toggleShift()
        // Uppercase is applied on the key side (while shifted the key's characters are uppercase)
        state.inputFlickEnglish("A")
        XCTAssertEqual(state.shift, .off)
        state.inputFlickEnglish("b")
        XCTAssertEqual(proxy.before, "Ab")
    }

    func testFlickEnglishCapsLockStays() {
        state.switchTab()
        state.toggleShift()
        state.toggleShift()
        state.inputFlickEnglish("A")
        state.inputFlickEnglish("B")
        XCTAssertEqual(state.shift, .locked)
    }

    func testQwertySingleShiftUppercasesOneLetter() {
        state.toggleLayout()
        state.toggleShift()
        state.inputQwerty("h")
        state.inputQwerty("i")
        XCTAssertEqual(proxy.before, "Hi")
        XCTAssertEqual(state.shift, .off)
    }

    func testQwertyCapsLockUppercasesAll() {
        state.toggleLayout()
        state.toggleShift()
        state.toggleShift()
        state.inputQwerty("o")
        state.inputQwerty("k")
        XCTAssertEqual(proxy.before, "OK")
        XCTAssertEqual(state.shift, .locked)
    }

    func testSwitchingTabResetsShift() {
        state.switchTab()
        state.toggleShift()
        state.switchTab()
        XCTAssertEqual(state.shift, .off)
    }
}

/// QWERTY English word completion
final class EnglishCompletionTests: KeyboardStateTestCase {
    override func setUp() async throws {
        try await super.setUp()
        state.toggleLayout()
    }

    private func typeQwerty(_ text: String) {
        for character in text {
            state.inputQwerty(String(character))
        }
    }

    func testCompletionsAppearWhileTypingAWord() {
        typeQwerty("hel")
        XCTAssertFalse(state.barItems.isEmpty, "「hel」の補完が出ない")
        XCTAssertFalse(state.barItems.contains("hel"))
    }

    func testTappingCompletionReplacesWordAndAddsSpace() {
        proxy.reset(before: "say ")
        typeQwerty("hel")
        guard let completion = state.barItems.first else { return XCTFail("補完が出ない") }
        state.tapBarItem(0)
        XCTAssertEqual(proxy.before, "say \(completion) ")
        XCTAssertTrue(state.barItems.isEmpty)
    }

    func testPunctuationAfterCompletionRemovesTheSpace() {
        typeQwerty("hel")
        guard let completion = state.barItems.first else { return XCTFail("補完が出ない") }
        state.tapBarItem(0)
        state.inputQwerty(".")
        XCTAssertEqual(proxy.before, "\(completion).")
    }

    func testCompletionsFollowCapitalization() {
        state.toggleShift()
        typeQwerty("hel")
        XCTAssertFalse(state.barItems.isEmpty)
        for item in state.barItems {
            XCTAssertEqual(item.first.map { $0.isUppercase }, true, "大文字で始まらない: \(item)")
        }
    }

    func testDeleteShortensWord() {
        typeQwerty("hello")
        state.delete()
        XCTAssertEqual(proxy.before, "hell")
        XCTAssertFalse(state.barItems.isEmpty)
    }

    func testNoCompletionsInFlickEnglish() {
        state.toggleLayout()
        state.switchTab()
        state.inputFlickEnglish("h")
        state.inputFlickEnglish("e")
        XCTAssertTrue(state.barItems.isEmpty)
    }
}

/// Showing emoji with ":name"
final class EmojiNameTests: KeyboardStateTestCase {
    private func typeDirect(_ text: String) {
        for character in text {
            state.inputDirect(String(character))
        }
    }

    func testColonAndNameShowsMatchingEmoji() {
        proxy.reset(before: "ok ")
        typeDirect(":thi")
        guard let index = state.barItems.firstIndex(where: { $0.hasPrefix("🤔") }) else {
            return XCTFail("「:thi」で 🤔 が出ない: \(state.barItems.prefix(5))")
        }
        state.tapBarItem(index)
        XCTAssertEqual(proxy.before, "ok 🤔")
        XCTAssertTrue(state.barItems.isEmpty)
    }

    func testOneCharacterNameShowsNothingYet() {
        typeDirect(":t")
        XCTAssertTrue(state.barItems.isEmpty)
    }

    func testTimeDoesNotShowEmoji() {
        typeDirect("12:30")
        XCTAssertTrue(state.barItems.isEmpty)
    }

    func testClosingColonEndsName() {
        typeDirect(":smile:")
        XCTAssertTrue(state.barItems.isEmpty)
    }

    func testDeletingBackToColonAndRetyping() {
        typeDirect(":th")
        state.delete()
        XCTAssertTrue(state.barItems.isEmpty)
        typeDirect("hi")
        XCTAssertTrue(state.barItems.contains { $0.hasPrefix("🤔") })
    }

    /// In flick, ":" is on the numbers page, so the name input continues even when moving between pages
    func testNameContinuesAcrossTabSwitch() {
        state.switchTab()
        state.switchTab()
        state.inputDirect(":")
        state.switchTab()
        state.switchTab()
        for letter in ["t", "h", "i"] {
            state.inputFlickEnglish(letter)
        }
        XCTAssertTrue(state.barItems.contains { $0.hasPrefix("🤔") })
    }

    func testEmojiFromPickerIsRememberedAsRecent() {
        state.openEmoji()
        XCTAssertTrue(state.isEmojiVisible)
        state.inputEmoji("🤔")
        XCTAssertEqual(proxy.before, "🤔")
        state.closeEmoji()
        XCTAssertFalse(state.isEmojiVisible)
        // The next time the list is opened it starts from "Recently used"
        let model = EmojiModel()
        model.open()
        XCTAssertEqual(model.category, .recent)
        XCTAssertEqual(model.emojis.first, "🤔")
    }

    func testOpeningEmojiCommitsComposingText() {
        type("あ")
        state.openEmoji()
        XCTAssertEqual(proxy.committed, "あ")
        XCTAssertFalse(state.isComposing)
    }
}

/// Settings changed in the app, and snippets
@MainActor
final class KeyboardSettingsTests: KeyboardStateTestCase {
    override func tearDown() async throws {
        KeyboardSettings.accentColor = KeyboardSettings.defaultAccentColor
        KeyboardSettings.wideAlignment = .center
        KeyboardSettings.deleteFlickDistance = KeyboardSettings.defaultDeleteFlickDistance
        SnippetStore.save([])
        try await super.tearDown()
    }

    func testReloadSettingsPicksUpAccentAndAlignment() {
        KeyboardSettings.accentColor = "34C759"
        KeyboardSettings.wideAlignment = .trailing
        state.reloadSettings()
        XCTAssertEqual(state.accent, Color(hex: "34C759"))
        XCTAssertEqual(state.wideAlignment, .trailing)
    }

    func testHexColorFallsBackToBlue() {
        XCTAssertEqual(Color(hex: "zz"), Color(hex: "3478F6"))
        XCTAssertEqual(Color(hex: "FF0000"), Color(red: 1, green: 0, blue: 0))
    }

    func testDeleteFlickDistanceDefaultsWhenUnset() {
        KeyboardSettings.deleteFlickDistance = 0
        XCTAssertEqual(KeyboardSettings.deleteFlickDistance, KeyboardSettings.defaultDeleteFlickDistance)
        KeyboardSettings.deleteFlickDistance = 64
        XCTAssertEqual(KeyboardSettings.deleteFlickDistance, 64)
    }

    func testWideAlignmentMapping() {
        XCTAssertEqual(KeyboardSettings.WideAlignment.leading.alignment, .leading)
        XCTAssertEqual(KeyboardSettings.WideAlignment.center.alignment, .center)
        XCTAssertEqual(KeyboardSettings.WideAlignment.trailing.alignment, .trailing)
    }

    func testInsertSnippetCommitsComposingTextFirst() {
        type("あ")
        state.insertSnippet(Snippet(text: "定型\n文"))
        XCTAssertEqual(proxy.committed, "あ定型\n文")
        XCTAssertFalse(state.isComposing)
    }

    /// The app's snippet screen (snippetMenuRows in SnippetListView) explains that the list shows 6 items
    func testSnippetMenuShowsSixRows() {
        XCTAssertEqual(SnippetMenuLayout.maxRows, 6)
    }

    func testSnippetMenuLoadsSavedSnippetsUpToMaxRows() {
        SnippetStore.save((1...8).map { Snippet(text: "定型文\($0)") })
        let menu = SnippetMenuModel()
        menu.show(keyboardWidth: 400, minX: 60)
        XCTAssertTrue(menu.isVisible)
        XCTAssertEqual(menu.snippets.map(\.text), (1...6).map { "定型文\($0)" })
        menu.hide()
        XCTAssertFalse(menu.isVisible)
        XCTAssertNil(menu.hovered)
    }

    func testSnippetMenuRowUnderFinger() {
        let rows = 3
        let frame = SnippetMenuLayout.frame(keyboardWidth: 400, minX: 60, rows: rows)
        XCTAssertEqual(frame.maxY, KeyboardView.totalHeight - KeyboardView.padding)
        func index(_ x: CGFloat, _ y: CGFloat) -> Int? {
            SnippetMenuLayout.index(at: CGPoint(x: x, y: y), keyboardWidth: 400, minX: 60, rows: rows)
        }
        // Over the globe key (left of the list) nothing is selected yet
        XCTAssertNil(index(50, frame.maxY - 5))
        XCTAssertEqual(index(100, frame.minY + 5), 0)
        XCTAssertEqual(index(100, frame.minY + SnippetMenuLayout.rowHeight + 5), 1)
        XCTAssertEqual(index(100, frame.maxY - 5), 2)
        // Even when the finger goes above or below the list, the edge row stays selected
        XCTAssertEqual(index(100, 0), 0)
        XCTAssertEqual(index(100, frame.maxY + 50), 2)
        XCTAssertNil(SnippetMenuLayout.index(at: CGPoint(x: 100, y: 100), keyboardWidth: 400, minX: 60, rows: 0))
    }

    func testSnippetStoreRoundTrip() {
        let snippets = [Snippet(text: "a"), Snippet(text: "改行\nあり")]
        SnippetStore.save(snippets)
        XCTAssertEqual(SnippetStore.load(), snippets)
    }
}
