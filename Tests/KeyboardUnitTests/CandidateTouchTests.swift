import XCTest
@testable import KeyboardTestHost

/// Which candidate to select when the list changes between pressing and releasing a candidate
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

    /// When there are two of the same text: the one at the same position if there, otherwise the first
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
