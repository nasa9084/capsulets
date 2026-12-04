import XCTest
@testable import KeyboardTestHost

final class FlickDirectionTests: XCTestCase {
    private let labels = ["あ", "い", "う", "え", "お"]

    private func direction(dx: CGFloat, dy: CGFloat, labels: [String]? = nil) -> Int {
        FlickKey.kanaDirection(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100 + dx, y: 100 + dy), labels: labels ?? self.labels)
    }

    func testSmallMovementIsCenter() {
        XCTAssertEqual(direction(dx: 0, dy: 0), 0)
        XCTAssertEqual(direction(dx: 15, dy: 0), 0)
        XCTAssertEqual(direction(dx: 10, dy: -15), 0)
    }

    func testFourDirections() {
        XCTAssertEqual(direction(dx: -16, dy: 0), 1)
        XCTAssertEqual(direction(dx: 0, dy: -16), 2)
        XCTAssertEqual(direction(dx: 16, dy: 0), 3)
        XCTAssertEqual(direction(dx: 0, dy: 16), 4)
    }

    func testLargerAxisWins() {
        XCTAssertEqual(direction(dx: 30, dy: 20), 3)
        XCTAssertEqual(direction(dx: 20, dy: 30), 4)
    }

    func testDirectionWithoutLabelFallsBackToCenter() {
        XCTAssertEqual(direction(dx: 0, dy: 30, labels: ["や", "（", "ゆ", "）", ""]), 0)
    }
}
