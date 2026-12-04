import XCTest
@testable import KeyboardTestHost

/// The test base. Restore the layout and emoji history changed by the previous test, then build the keyboard state
@MainActor
class KeyboardStateTestCase: XCTestCase {
    var state: KeyboardState!
    var proxy: FakeTextProxy!

    override func setUp() async throws {
        UserDefaults.standard.set("flick", forKey: "keyboard.layout")
        UserDefaults.standard.removeObject(forKey: "keyboard.recentEmoji")
        state = KeyboardState()
        proxy = FakeTextProxy()
        state.proxyOverride = proxy
    }

    override func tearDown() async throws {
        state.commitAsIs()
        state = nil
        proxy = nil
        UserDefaults.standard.set("flick", forKey: "keyboard.layout")
    }

    func type(_ kana: String) {
        for character in kana {
            state.inputKana(String(character))
        }
    }
}

/// The candidate list opened with the "convert" key, and adjusting the conversion range
final class CandidatePanelTests: KeyboardStateTestCase {
    func testSpaceWhileComposingOpensPanelAndSelectsFirstCandidate() {
        type("かんじ")
        state.space()
        XCTAssertTrue(state.isCandidatePanelOpen)
        XCTAssertEqual(state.selectedCandidate, 0)
        // The selected candidate appears as the unconfirmed text
        XCTAssertEqual(proxy.marked, state.candidates[0].text)
        XCTAssertEqual(proxy.committed, "")
    }

    func testSpaceWithoutComposingInsertsSpace() {
        proxy.reset(before: "a")
        state.space()
        XCTAssertFalse(state.isCandidatePanelOpen)
        XCTAssertEqual(proxy.before, "a ")
    }

    func testNextCandidateAdvancesAndWraps() {
        type("かんじ")
        state.space()
        let count = state.candidates.count
        XCTAssertGreaterThan(count, 1)
        state.nextCandidate()
        XCTAssertEqual(state.selectedCandidate, 1)
        XCTAssertEqual(proxy.marked, state.candidates[1].text)
        for _ in 1..<count {
            state.nextCandidate()
        }
        XCTAssertEqual(state.selectedCandidate, 0)
    }

    func testSpaceAgainSelectsNextCandidate() {
        type("かんじ")
        state.space()
        state.space()
        XCTAssertEqual(state.selectedCandidate, 1)
    }

    func testEnterCommitsSelectedCandidate() {
        type("かんじ")
        state.space()
        state.nextCandidate()
        let expected = state.candidates[1].text
        state.enter()
        XCTAssertEqual(proxy.committed, expected)
        XCTAssertEqual(proxy.marked, "")
        XCTAssertFalse(state.isComposing)
        XCTAssertFalse(state.isCandidatePanelOpen)
    }

    func testClosePanelKeepsKana() {
        type("かんじ")
        state.space()
        state.closeCandidatePanel()
        XCTAssertFalse(state.isCandidatePanelOpen)
        XCTAssertNil(state.selectedCandidate)
        XCTAssertTrue(state.isComposing)
        XCTAssertEqual(proxy.marked, "かんじ")
    }

    func testEnterWithoutComposingInsertsNewline() {
        proxy.reset(before: "a")
        state.enter()
        XCTAssertEqual(proxy.before, "a\n")
    }

    func testEnterWhileComposingWithoutSelectionCommitsKana() {
        type("かんじ")
        state.enter()
        XCTAssertEqual(proxy.committed, "かんじ")
        XCTAssertFalse(state.isComposing)
    }
}

/// Arrow keys. While composing they shrink or extend the conversion range, otherwise they move the cursor
final class ConversionRangeTests: KeyboardStateTestCase {
    func testLeftArrowShrinksTarget() {
        type("かんじ")
        XCTAssertEqual(state.targetText, "かんじ")
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "かん")
        XCTAssertEqual(state.composingText, "かんじ")
        // The composing text stays as is
        XCTAssertEqual(proxy.marked, "かんじ")
    }

    func testTargetNeverBecomesEmpty() {
        type("かん")
        state.moveCursor(-1)
        state.moveCursor(-1)
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "か")
    }

    func testRightArrowExtendsTargetUpToTheEnd() {
        type("かんじ")
        state.moveCursor(-2)
        XCTAssertEqual(state.targetText, "か")
        state.moveCursor(1)
        XCTAssertEqual(state.targetText, "かん")
        state.moveCursor(1)
        state.moveCursor(1)
        XCTAssertEqual(state.targetText, "かんじ")
    }

    func testArrowsMoveCursorWhenNotComposing() {
        proxy.reset(before: "ab", after: "c")
        state.moveCursor(-1)
        XCTAssertEqual(proxy.before, "a")
        XCTAssertEqual(proxy.after, "bc")
        state.moveCursor(1)
        state.moveCursor(1)
        XCTAssertEqual(proxy.before, "abc")
        XCTAssertEqual(proxy.after, "")
    }

    func testRangeAdjustmentInPanelKeepsSelectionOnFirstCandidate() {
        type("かんじ")
        state.space()
        state.nextCandidate()
        state.moveCursor(-1)
        XCTAssertTrue(state.isCandidatePanelOpen)
        XCTAssertEqual(state.selectedCandidate, 0)
        XCTAssertEqual(state.targetText, "かん")
        XCTAssertTrue(proxy.marked.hasSuffix("じ"), "範囲の外の「じ」がひらがなのまま残らない: \(proxy.marked)")
    }
}

/// When the candidate covers only part of the input (partial commit). Previously the remainder disappeared or was entered twice
final class PartialCommitTests: KeyboardStateTestCase {
    private let reading = "あいしゃせいしん"

    func testTappingCandidateForFirstPartKeepsRestComposing() {
        type(reading)
        state.moveCursor(-4)
        XCTAssertEqual(state.targetText, "あいしゃ")
        let candidate = state.candidates[0].text
        state.tapBarItem(0)
        XCTAssertEqual(proxy.committed, candidate)
        XCTAssertTrue(state.isComposing)
        // Only the trailing part of the reading remains as is (it does not disappear or get doubled)
        XCTAssertTrue(reading.hasSuffix(proxy.marked), "残りが読みの後ろの部分でない: \(proxy.marked)")
        XCTAssertTrue(proxy.marked.hasSuffix("せいしん"), "残りが失われた: \(proxy.marked)")
        let rest = proxy.marked
        state.commitAsIs()
        XCTAssertEqual(proxy.committed, candidate + rest)
        XCTAssertEqual(proxy.marked, "")
    }

    func testCommittingRestAfterPartialCommitConvertsOnlyTheRest() {
        type(reading)
        state.moveCursor(-4)
        let first = state.candidates[0].text
        state.tapBarItem(0)
        // The candidates for the remainder are made from the remaining reading
        XCTAssertEqual(state.targetText, proxy.marked)
        let second = state.candidates[0].text
        state.tapBarItem(0)
        XCTAssertEqual(proxy.committed, first + second)
        XCTAssertFalse(state.isComposing)
    }

    func testPartialCommitInPanelContinuesWithRest() {
        type(reading)
        state.space()
        state.moveCursor(-4)
        let first = state.candidates[0].text
        state.enter()
        XCTAssertEqual(proxy.committed, first)
        // The list stays open, with the first candidate of the remainder selected
        XCTAssertTrue(state.isCandidatePanelOpen)
        XCTAssertEqual(state.selectedCandidate, 0)
        let second = state.candidates[0].text
        XCTAssertEqual(proxy.marked, second)
        state.enter()
        XCTAssertEqual(proxy.committed, first + second)
        XCTAssertEqual(proxy.marked, "")
        XCTAssertFalse(state.isCandidatePanelOpen)
    }

    func testDeletingAfterPartialCommitOnlyTouchesTheRest() {
        type(reading)
        state.moveCursor(-4)
        let first = state.candidates[0].text
        state.tapBarItem(0)
        let rest = proxy.marked
        state.delete()
        XCTAssertEqual(proxy.committed, first)
        XCTAssertEqual(proxy.marked, String(rest.dropLast()))
    }
}

/// When the app empties the text field (for example, sent without committing in LINE)
final class ExternalTextChangeTests: KeyboardStateTestCase {
    func testClearedFieldDiscardsComposition() {
        type("あい")
        proxy.clearByHostApp()
        state.handleExternalTextChange()
        XCTAssertFalse(state.isComposing)
        // The next typed characters do not include the already-sent text again
        state.inputKana("う")
        XCTAssertEqual(proxy.marked, "う")
        XCTAssertEqual(proxy.committed, "")
        state.commitAsIs()
        XCTAssertEqual(proxy.committed, "う")
    }

    func testChangeWithTextStillInFieldKeepsComposition() {
        proxy.reset(before: "前")
        type("あい")
        state.handleExternalTextChange()
        XCTAssertTrue(state.isComposing)
        XCTAssertEqual(proxy.marked, "あい")
    }

    func testChangeWhileNotComposingDoesNothing() {
        proxy.reset(before: "abc")
        state.handleExternalTextChange()
        XCTAssertFalse(state.isComposing)
        XCTAssertEqual(proxy.committed, "abc")
    }
}

/// The "゛゜小" key
final class KanaModifierTests: KeyboardStateTestCase {
    func testVariantTable() {
        XCTAssertEqual(KanaTable.nextVariant(of: "つ"), "っ")
        XCTAssertEqual(KanaTable.nextVariant(of: "っ"), "づ")
        XCTAssertEqual(KanaTable.nextVariant(of: "づ"), "つ")
        XCTAssertEqual(KanaTable.nextVariant(of: "う"), "ぅ")
        XCTAssertEqual(KanaTable.nextVariant(of: "ぅ"), "ゔ")
        XCTAssertEqual(KanaTable.nextVariant(of: "や"), "ゃ")
        XCTAssertEqual(KanaTable.nextVariant(of: "ゃ"), "や")
        XCTAssertNil(KanaTable.nextVariant(of: "ん"))
        XCTAssertNil(KanaTable.nextVariant(of: "a"))
    }

    func testModifiesOnlyLastCharacter() {
        type("しよ")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "しょ")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "しよ")
    }

    func testCharacterWithoutVariantIsUnchanged() {
        type("ん")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "ん")
    }

    func testDoesNothingWhenNotComposing() {
        proxy.reset(before: "は")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.committed, "は")
        XCTAssertFalse(state.isComposing)
    }

    /// When the range was shrunk with an arrow, switch the character just before the cursor
    func testModifiesCharacterBeforeCursor() {
        type("はは")
        state.moveCursor(-1)
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "ばは")
    }
}

/// Tests that record behaviors of concern (which may be product bugs)
final class SuspiciousConversionTests: KeyboardStateTestCase {
    /// Even when the range is shrunk to "かん" with an arrow, prediction candidates that include a reading beyond the range, such as "感じ" (じ), appear.
    /// Choosing one leaves the remaining "じ" composing, and committing gives "感じじ"
    func testPredictionBeyondNarrowedRangeDuplicatesRest() {
        type("かんじ")
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "かん")
        // While the range is being shrunk, do not show prediction candidates that include beyond the range
        XCTAssertFalse(state.candidates.contains { $0.text == "感じ" })
        XCTAssertFalse(state.candidates.isEmpty)
        // Once the range is restored to the whole, they may appear again (whether they do depends on the dictionary)
        state.moveCursor(1)
        XCTAssertEqual(state.targetText, "かんじ")
    }
}

/// Check with logic alone the same steps as the UI test (KeyboardKanaUITests)
final class PanelRangeSequenceTests: KeyboardStateTestCase {
    func testShrinkTwiceThenConfirmKeepsPanelForRest() {
        type("かんじ")
        state.space()
        state.moveCursor(-1)
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "か")
        XCTAssertTrue(proxy.marked.hasSuffix("んじ"), proxy.marked)
        state.enter()
        XCTAssertTrue(state.isComposing, "残りの変換に続かない（確定: \(proxy.committed)）")
        XCTAssertTrue(state.isCandidatePanelOpen)
        XCTAssertFalse(state.candidates.isEmpty)
        let prefix = proxy.committed
        state.enter()
        XCTAssertFalse(state.isComposing)
        XCTAssertTrue(proxy.committed.hasPrefix(prefix))
        XCTAssertGreaterThan(proxy.committed.count, prefix.count)
    }

    func testShrinkOnceThenConfirm() {
        type("かんじ")
        state.space()
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "かん")
        let selected = state.candidates[0]
        state.enter()
        // When a candidate that includes beyond the range, such as "感じ", is first, the remaining "じ" is duplicated (SuspiciousConversionTests)
        XCTAssertTrue(state.isComposing, "残りの変換に続かない（確定: \(proxy.committed)、選んだ候補: \(selected.text)）")
    }
}
