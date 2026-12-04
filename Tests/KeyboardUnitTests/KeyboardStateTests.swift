import XCTest
@testable import KeyboardTestHost

/// The flow of input → conversion → commit. Uses FakeTextProxy in place of the text field
@MainActor
final class KeyboardStateTests: XCTestCase {
    private var state: KeyboardState!
    private var proxy: FakeTextProxy!

    override func setUp() async throws {
        state = KeyboardState()
        proxy = FakeTextProxy()
        state.proxyOverride = proxy
    }

    override func tearDown() async throws {
        state.commitAsIs()
        state = nil
        proxy = nil
    }

    func testKanaIsShownAsMarkedText() {
        state.inputKana("あ")
        state.inputKana("い")
        XCTAssertTrue(state.isComposing)
        XCTAssertEqual(proxy.marked, "あい")
        XCTAssertEqual(proxy.committed, "")
    }

    func testCommitAsIsKeepsKana() {
        state.inputKana("あ")
        state.inputKana("い")
        state.commitAsIs()
        XCTAssertFalse(state.isComposing)
        XCTAssertEqual(proxy.committed, "あい")
        XCTAssertEqual(proxy.marked, "")
    }

    func testCandidatesAppearAndTappingOneCommits() {
        for kana in ["に", "ほ", "ん"] {
            state.inputKana(kana)
        }
        XCTAssertFalse(state.barItems.isEmpty)
        guard let index = state.barItems.firstIndex(of: "日本") else {
            return XCTFail("候補に「日本」がない: \(state.barItems.prefix(10))")
        }
        state.tapBarItem(index)
        XCTAssertEqual(proxy.committed, "日本")
        XCTAssertEqual(proxy.marked, "")
        XCTAssertFalse(state.isComposing)
    }

    func testModifyLastCharacterCyclesDakuten() {
        state.inputKana("は")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "ば")
        state.modifyLastCharacter()
        XCTAssertEqual(proxy.marked, "ぱ")
    }

    func testDeleteRemovesComposingCharacter() {
        state.inputKana("あ")
        state.inputKana("い")
        state.delete()
        XCTAssertEqual(proxy.marked, "あ")
        state.delete()
        XCTAssertFalse(state.isComposing)
        XCTAssertEqual(proxy.marked, "")
    }

    func testDirectInputCommitsComposingTextFirst() {
        state.inputKana("あ")
        state.inputDirect("1")
        XCTAssertEqual(proxy.committed, "あ1")
        XCTAssertFalse(state.isComposing)
    }
}
