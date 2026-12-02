import XCTest
@testable import KeyboardTestHost

/// 候補を押してから離すまでに一覧が変わったとき、どの候補を選ぶか
final class CandidateTouchTests: XCTestCase {
    private func resolve(_ old: [String], _ index: Int, _ new: [String]) -> Int? {
        CandidateTouch.resolvePressedCandidate(oldItems: old, oldIndex: index, newItems: new)
    }

    func testUnchangedListKeepsIndex() {
        XCTAssertEqual(resolve(["愛", "藍", "あい"], 1, ["愛", "藍", "あい"]), 1)
        XCTAssertEqual(resolve(["愛"], 0, ["愛"]), 0)
    }

    func testSameTextAtSameIndexInChangedList() {
        XCTAssertEqual(resolve(["愛", "藍", "あい"], 1, ["相", "藍", "合い", "IA"]), 1)
    }

    func testSameTextMovedToAnotherIndex() {
        XCTAssertEqual(resolve(["愛", "藍", "あい"], 1, ["藍", "愛"]), 0)
        XCTAssertEqual(resolve(["愛", "藍"], 0, ["相", "合", "愛"]), 2)
    }

    func testTextGoneIsNil() {
        XCTAssertNil(resolve(["愛", "藍"], 1, ["相", "合"]))
    }

    /// 同じ文字が 2 つあるとき: 同じ位置にあればそこ、なければ最初のもの
    func testDuplicates() {
        XCTAssertEqual(resolve(["あ", "亜", "あ"], 2, ["亜", "あ", "あ"]), 2)
        XCTAssertEqual(resolve(["あ", "亜", "あ"], 2, ["あ", "亜"]), 0)
        XCTAssertEqual(resolve(["亜", "あ"], 1, ["あ", "x", "あ"]), 0)
    }

    func testIndexOutOfRangeIsNil() {
        XCTAssertNil(resolve(["愛"], 1, ["愛"]))
        XCTAssertNil(resolve(["愛"], -1, ["愛"]))
    }

    func testEmptyLists() {
        XCTAssertNil(resolve([], 0, []))
        XCTAssertNil(resolve([], 0, ["愛"]))
        XCTAssertNil(resolve(["愛"], 0, []))
    }
}
