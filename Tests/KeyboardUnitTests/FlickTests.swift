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

    /// 速いフリックでは、付け替えられたタッチが最後の位置から少し離れて始まる（「ん」のつもりが別のキーの文字になる）
    func testFastFlickContinuingFartherAwayKeepsOriginalKey() {
        let model = FlickModel()
        let (keyWa, keyYa) = (UUID(), UUID())
        let wa = origin(CGPoint(x: 100, y: 200), ["わ", "を", "ん", "ー", ""])
        // 「わ」を押して、上に 20pt 動かしたところ
        _ = model.origin(owner: keyWa, location: CGPoint(x: 100, y: 180), own: wa)
        // そこから 30pt 先で、上のキーのタッチとして始まる
        let ya = origin(CGPoint(x: 100, y: 150), ["や", "「", "ゆ", "」", "よ"])
        let result = model.origin(owner: keyYa, location: CGPoint(x: 100, y: 150), own: ya)
        XCTAssertEqual(result.labels[0], "わ")
    }

    func testContinuesRule() {
        XCTAssertTrue(FlickModel.continues(gap: 5, moved: 0))
        // 動いていない指（押しているだけ）の近くに別の指が来ても、続きにはしない
        XCTAssertFalse(FlickModel.continues(gap: 30, moved: 2))
        XCTAssertTrue(FlickModel.continues(gap: 30, moved: 20))
        XCTAssertFalse(FlickModel.continues(gap: 40, moved: 20))
    }
}
