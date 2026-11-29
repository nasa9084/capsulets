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

/// フリックの途中でタッチが別のキーに移ったときの引き継ぎ
final class FlickAdoptionTests: XCTestCase {
    private func origin(_ start: CGPoint, _ labels: [String]) -> FlickModel.Origin {
        FlickModel.Origin(start: start, labels: labels, frame: .zero, action: { _ in })
    }

    func testTouchContinuingOnAnotherKeyKeepsOriginalKey() {
        let model = FlickModel()
        let (keyA, keyTa) = (UUID(), UUID())
        let a = origin(CGPoint(x: 50, y: 50), ["あ", "い", "う", "え", "お"])
        // 「あ」を押して、下に 10pt 動かしたところ
        _ = model.origin(owner: keyA, location: CGPoint(x: 50, y: 60), own: a)
        // 同じ指の位置から「た」のタッチとして始まる
        let ta = origin(CGPoint(x: 50, y: 62), ["た", "ち", "つ", "て", "と"])
        let result = model.origin(owner: keyTa, location: CGPoint(x: 50, y: 62), own: ta)
        XCTAssertEqual(result.labels[0], "あ")
        XCTAssertEqual(result.start, CGPoint(x: 50, y: 50))
        // その後も「あ」の続きとして扱う
        let later = model.origin(owner: keyTa, location: CGPoint(x: 50, y: 80), own: ta)
        XCTAssertEqual(later.labels[0], "あ")
    }

    func testTouchFarAwayIsSeparateKey() {
        let model = FlickModel()
        let (keyA, keyTa) = (UUID(), UUID())
        _ = model.origin(owner: keyA, location: CGPoint(x: 50, y: 60), own: origin(CGPoint(x: 50, y: 50), ["あ", "い", "う", "え", "お"]))
        // 別の指で、離れた場所の「た」を押した
        let ta = origin(CGPoint(x: 50, y: 110), ["た", "ち", "つ", "て", "と"])
        let result = model.origin(owner: keyTa, location: CGPoint(x: 50, y: 110), own: ta)
        XCTAssertEqual(result.labels[0], "た")
    }

    func testNextTouchAfterFinishIsSeparateKey() {
        let model = FlickModel()
        let (keyA, keyTa) = (UUID(), UUID())
        _ = model.origin(owner: keyA, location: CGPoint(x: 50, y: 60), own: origin(CGPoint(x: 50, y: 50), ["あ", "い", "う", "え", "お"]))
        model.finish(owner: keyA)
        let ta = origin(CGPoint(x: 50, y: 62), ["た", "ち", "つ", "て", "と"])
        let result = model.origin(owner: keyTa, location: CGPoint(x: 50, y: 62), own: ta)
        XCTAssertEqual(result.labels[0], "た")
    }
}
