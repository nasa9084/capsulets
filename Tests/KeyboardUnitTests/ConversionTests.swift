import XCTest
@testable import KeyboardTestHost

/// テストの土台。前回のテストで変わった配列や絵文字の履歴を戻してから、キーボードの状態を作る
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

/// 「変換」キーで開く候補の一覧と、変換する範囲の調整
final class CandidatePanelTests: KeyboardStateTestCase {
    func testSpaceWhileComposingOpensPanelAndSelectsFirstCandidate() {
        type("かんじ")
        state.space()
        XCTAssertTrue(state.isCandidatePanelOpen)
        XCTAssertEqual(state.selectedCandidate, 0)
        // 選んでいる候補が未確定の文字として出る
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

/// 矢印キー。入力中は変換する範囲を縮めたり伸ばしたりし、そうでなければカーソルを動かす
final class ConversionRangeTests: KeyboardStateTestCase {
    func testLeftArrowShrinksTarget() {
        type("かんじ")
        XCTAssertEqual(state.targetText, "かんじ")
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "かん")
        XCTAssertEqual(state.composingText, "かんじ")
        // 入力中の文字はそのまま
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

/// 候補が入力の途中までのとき（部分確定）。以前、残りが消えたり二重に入ったりした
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
        // 残りは、読みの後ろの部分だけがそのまま残る（消えない・二重にならない）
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
        // 残りの候補は、残りの読みから作られる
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
        // 一覧は開いたまま、残りの先頭の候補を選んでいる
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

/// アプリが入力欄を空にしたとき（LINE で未確定のまま送信したときなど）
final class ExternalTextChangeTests: KeyboardStateTestCase {
    func testClearedFieldDiscardsComposition() {
        type("あい")
        proxy.clearByHostApp()
        state.handleExternalTextChange()
        XCTAssertFalse(state.isComposing)
        // 次に打った文字に、送信済みの文字がもう一度入らない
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

/// 「゛゜小」キー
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

    /// 矢印で範囲を縮めたときは、カーソルの直前の文字を切り替える
    func testModifiesCharacterBeforeCursor() {
        type("はは")
        state.moveCursor(-1)
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "ばは")
    }
}

/// 気になる動き（製品のバグかもしれないもの）を記録しておくテスト
final class SuspiciousConversionTests: KeyboardStateTestCase {
    /// 矢印で範囲を「かん」に縮めても、「感じ」のように範囲の外の読み（じ）まで含む予測の候補が出る。
    /// それを選ぶと、残りの「じ」が入力中のまま残り、確定すると「感じじ」になる
    func testPredictionBeyondNarrowedRangeDuplicatesRest() {
        type("かんじ")
        state.moveCursor(-1)
        XCTAssertEqual(state.targetText, "かん")
        guard let index = state.candidates.firstIndex(where: { $0.text == "感じ" }) else {
            // 辞書によっては出ない。そのときは確かめることがない
            return
        }
        state.tapBarItem(index)
        state.commitAsIs()
        XCTExpectFailure("範囲を縮めたあとに、範囲の外まで含む予測の候補（感じ）を選ぶと「じ」が重複する（製品の挙動。直すかは別に判断）") {
            XCTAssertEqual(proxy.committed, "感じ")
        }
    }
}

/// UI テスト（KeyboardKanaUITests）と同じ手順を、ロジックだけで確かめる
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
        // 「感じ」のように範囲の外まで含む候補が先頭のときは、残りの「じ」が重複する（SuspiciousConversionTests）
        XCTAssertTrue(state.isComposing, "残りの変換に続かない（確定: \(proxy.committed)、選んだ候補: \(selected.text)）")
    }
}
