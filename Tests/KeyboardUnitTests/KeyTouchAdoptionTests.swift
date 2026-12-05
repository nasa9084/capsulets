import SwiftUI
import UIKit
import XCTest
@testable import KeyboardTestHost

/// A fast flick that iOS cancels and re-delivers as new touches must enter the character of the key where it began.
///
/// On real devices iOS sometimes cancels a fast-moving touch and delivers the same finger again as a new touch on the key
/// now under it. It can do that more than once in one flick (the continuing touch is cancelled too).
/// These tests host the real keyboard screen and feed the touch logic of the real key views (KeyTouchView) the calls
/// UIKit would make, in window coordinates. UITouch cannot be created with a position, so a plain object stands in for each touch
@MainActor
final class KeyTouchAdoptionTests: KeyboardStateTestCase {
    private var window: UIWindow!
    private var host: UIHostingController<KeyboardView>!
    /// One object per touch iOS delivers (only its identity is used)
    private var touches: [NSObject] = []

    override func setUp() async throws {
        try await super.setUp()
        KeyTouchStats.flush()
        host = UIHostingController(rootView: KeyboardView(state: state))
        host.safeAreaRegions = []
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow()
        }
        window.frame = CGRect(x: 0, y: 0, width: 390, height: KeyboardView.totalHeight)
        window.rootViewController = host
        window.isHidden = false
        // Wait until SwiftUI has made the key views
        for _ in 0..<40 where keyViews().count < 10 {
            window.layoutIfNeeded()
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    override func tearDown() async throws {
        window.isHidden = true
        window.rootViewController = nil
        window = nil
        host = nil
        touches = []
        KeyTouchStats.flush()
        try await super.tearDown()
    }

    // MARK: - Helpers

    private func keyViews(in view: UIView? = nil) -> [KeyTouchView] {
        guard let root = view ?? window else { return [] }
        var found: [KeyTouchView] = []
        for subview in root.subviews {
            if let key = subview as? KeyTouchView {
                found.append(key)
            }
            found += keyViews(in: subview)
        }
        return found
    }

    private func key(_ identifier: String) throws -> KeyTouchView {
        try XCTUnwrap(
            keyViews().first { $0.accessibilityIdentifier == identifier },
            "no key \(identifier) among \(keyViews().compactMap(\.accessibilityIdentifier))"
        )
    }

    /// The key's frame in window coordinates
    private func frame(_ key: KeyTouchView) -> CGRect {
        key.convert(key.bounds, to: nil)
    }

    private func center(_ key: KeyTouchView) -> CGPoint {
        let frame = frame(key)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// A new touch from iOS
    private func newTouch() -> ObjectIdentifier {
        let touch = NSObject()
        touches.append(touch)
        return ObjectIdentifier(touch)
    }

    /// Let any pending waits (cancel / continuation timers) run out
    private func settle() async {
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    /// One finger was used: one touch was counted, never two at once, and none is left counted as active
    private func assertOneFingerTally(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(KeyTouchStats.touches, 1, "touches", file: file, line: line)
        XCTAssertEqual(KeyTouchStats.maxSimultaneous, 1, "同時に最大", file: file, line: line)
        XCTAssertEqual(KeyTouchStats.active, 0, "touches still counted as active", file: file, line: line)
    }

    // MARK: - Adoption

    /// ゆ (up on や): cancelled once, continued on な, ended normally
    func testCancelledFlickContinuedOnKeyAboveEntersOriginalKey() async throws {
        let ya = try key("flick-や"), na = try key("flick-な")
        let origin = center(ya)
        func at(_ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x, y: origin.y + dy) }

        let first = newTouch()
        XCTAssertTrue(ya.touchBegan(first, at: at(0), time: 0))
        ya.touchMoved(first, to: at(-12), time: 0.016)
        ya.touchMoved(first, to: at(-24), time: 0.032)
        ya.touchCancelled(first)

        let second = newTouch()
        XCTAssertTrue(frame(na).contains(at(-36)))
        XCTAssertTrue(na.touchBegan(second, at: at(-36), time: 0.048))
        na.touchMoved(second, to: at(-48), time: 0.064)
        XCTAssertEqual(state.flick.preview?.text, "ゆ")
        na.touchEnded(second, at: at(-60), time: 0.08)

        await settle()
        XCTAssertEqual(proxy.marked, "ゆ")
        XCTAssertNil(state.flick.preview)
        assertOneFingerTally()
        XCTAssertEqual(KeyTouchStats.cancelled, 1)
        XCTAssertEqual(KeyTouchStats.linked, 1)
    }

    /// ゆ, not ぬ: the touch continuing on な is cancelled as well, and the finger comes back as a third touch on な
    func testContinuationCancelledAgainStillEntersOriginalKey() async throws {
        let ya = try key("flick-や"), na = try key("flick-な")
        let origin = center(ya)
        func at(_ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x, y: origin.y + dy) }

        let first = newTouch()
        ya.touchBegan(first, at: at(0), time: 0)
        ya.touchMoved(first, to: at(-12), time: 0.016)
        ya.touchMoved(first, to: at(-24), time: 0.032)
        ya.touchCancelled(first)

        let second = newTouch()
        na.touchBegan(second, at: at(-36), time: 0.048)
        na.touchMoved(second, to: at(-48), time: 0.064)
        XCTAssertEqual(state.flick.preview?.text, "ゆ")
        na.touchCancelled(second)

        let third = newTouch()
        XCTAssertTrue(frame(na).contains(at(-60)))
        XCTAssertTrue(na.touchBegan(third, at: at(-60), time: 0.08))
        na.touchMoved(third, to: at(-72), time: 0.096)
        XCTAssertEqual(state.flick.preview?.text, "ゆ", "な must not show its own preview")
        XCTAssertTrue(frame(na).contains(at(-78)))
        na.touchEnded(third, at: at(-78), time: 0.112)

        await settle()
        XCTAssertEqual(proxy.marked, "ゆ", "the character must come from や (where the flick began), not な")
        assertOneFingerTally()
        XCTAssertEqual(KeyTouchStats.cancelled, 2)
        XCTAssertEqual(KeyTouchStats.linked, 2)
    }

    /// ゆ, not く: new touches arrive before the cancels, and the finger travels two rows up (な, then か)
    func testNewTouchesArrivingBeforeCancelsAcrossTwoRowsEnterOriginalKey() async throws {
        let ya = try key("flick-や"), na = try key("flick-な"), ka = try key("flick-か")
        let origin = center(ya)
        func at(_ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x, y: origin.y + dy) }

        let first = newTouch()
        ya.touchBegan(first, at: at(0), time: 0)
        ya.touchMoved(first, to: at(-12), time: 0.016)
        ya.touchMoved(first, to: at(-24), time: 0.032)

        // The new touch on な comes first; the cancel of や follows
        let second = newTouch()
        XCTAssertTrue(frame(na).contains(at(-34)))
        na.touchBegan(second, at: at(-34), time: 0.04)
        ya.touchCancelled(first)
        na.touchMoved(second, to: at(-44), time: 0.056)
        na.touchMoved(second, to: at(-56), time: 0.072)
        na.touchMoved(second, to: at(-68), time: 0.088)
        XCTAssertEqual(state.flick.preview?.text, "ゆ")

        // Again: the new touch on か comes first, then the touch on な is cancelled
        let third = newTouch()
        XCTAssertTrue(frame(ka).contains(at(-92)))
        ka.touchBegan(third, at: at(-92), time: 0.104)
        na.touchCancelled(second)
        ka.touchMoved(third, to: at(-100), time: 0.12)
        XCTAssertEqual(state.flick.preview?.text, "ゆ", "か must not show its own preview")
        ka.touchEnded(third, at: at(-115), time: 0.136)

        await settle()
        XCTAssertEqual(proxy.marked, "ゆ", "the character must come from や, not か")
        assertOneFingerTally()
        XCTAssertEqual(KeyTouchStats.cancelled, 2)
        XCTAssertEqual(KeyTouchStats.linked, 2)
    }

    /// へ (right on は): continued on the cursor-right function key, cancelled there, and re-delivered on it again.
    /// The function key must not move the cursor
    func testFlickContinuedOnFunctionKeyDoesNotFireTheFunctionKey() async throws {
        proxy.reset(before: "ab", after: "cd")
        let ha = try key("flick-は"), right = try key("cursor-right")
        let origin = center(ha)
        func at(_ dx: CGFloat) -> CGPoint { CGPoint(x: origin.x + dx, y: origin.y) }

        let first = newTouch()
        ha.touchBegan(first, at: at(0), time: 0)
        ha.touchMoved(first, to: at(15), time: 0.016)
        ha.touchMoved(first, to: at(30), time: 0.032)
        ha.touchCancelled(first)

        let second = newTouch()
        XCTAssertTrue(frame(right).contains(at(48)))
        right.touchBegan(second, at: at(48), time: 0.048)
        right.touchMoved(second, to: at(58), time: 0.064)
        XCTAssertEqual(state.flick.preview?.text, "へ")
        right.touchCancelled(second)

        let third = newTouch()
        XCTAssertTrue(right.touchBegan(third, at: at(68), time: 0.08))
        right.touchMoved(third, to: at(72), time: 0.088)
        right.touchEnded(third, at: at(75), time: 0.096)

        await settle()
        XCTAssertEqual(proxy.marked, "へ")
        XCTAssertEqual(proxy.before, "ab", "the cursor-right key must not have fired")
        XCTAssertEqual(proxy.after, "cd", "the cursor-right key must not have fired")
        assertOneFingerTally()
    }

    /// ゆ: iOS re-delivers the cancelled finger on the same key (it had not left や yet)
    func testReDeliveryOnTheSameKeyContinues() async throws {
        let ya = try key("flick-や")
        let origin = center(ya)
        func at(_ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x, y: origin.y + dy) }

        let first = newTouch()
        ya.touchBegan(first, at: at(0), time: 0)
        ya.touchMoved(first, to: at(-6), time: 0.016)
        ya.touchMoved(first, to: at(-12), time: 0.032)
        ya.touchCancelled(first)

        let second = newTouch()
        XCTAssertTrue(ya.touchBegan(second, at: at(-18), time: 0.048))
        ya.touchEnded(second, at: at(-30), time: 0.064)

        await settle()
        XCTAssertEqual(proxy.marked, "ゆ")
        assertOneFingerTally()
    }

    /// A different finger on a far key is not taken for a continuation: both keys enter their own characters
    func testSeparateFingerIsHandledByItsOwnKey() async throws {
        let ya = try key("flick-や"), a = try key("flick-あ")
        let first = newTouch(), second = newTouch()
        ya.touchBegan(first, at: center(ya), time: 0)
        a.touchBegan(second, at: center(a), time: 0.01)
        a.touchEnded(second, at: center(a), time: 0.05)
        ya.touchEnded(first, at: center(ya), time: 0.06)

        await settle()
        XCTAssertEqual(proxy.marked, "あや")
        XCTAssertEqual(KeyTouchStats.touches, 2)
        XCTAssertEqual(KeyTouchStats.maxSimultaneous, 2)
        XCTAssertEqual(KeyTouchStats.active, 0)
        XCTAssertEqual(KeyTouchStats.linked, 0)
    }

    /// A short flick (under KeyTouchView.cancelledFlickDistance) that is cancelled with no continuation enters nothing,
    /// and leaves nothing counted as active
    func testCancelWithoutContinuationEntersNothing() async throws {
        let ya = try key("flick-や")
        let origin = center(ya)
        let first = newTouch()
        ya.touchBegan(first, at: origin, time: 0)
        ya.touchMoved(first, to: CGPoint(x: origin.x, y: origin.y - 20), time: 0.016)
        ya.touchCancelled(first)

        await settle()
        XCTAssertEqual(proxy.marked, "")
        XCTAssertNil(state.flick.preview)
        assertOneFingerTally()
        XCTAssertEqual(KeyTouchStats.cancelled, 1)
        XCTAssertEqual(KeyTouchStats.linked, 0)
    }

    /// す (up on さ): an up-flick from the top row is cancelled as it leaves the keys, and no new touch reaches any key.
    /// After the adoption window it is entered in its last direction
    func testTopRowUpFlickCancelledWithNoContinuationEntersItsLastDirection() async throws {
        let sa = try key("flick-さ")
        let origin = center(sa)
        func at(_ dy: CGFloat) -> CGPoint { CGPoint(x: origin.x, y: origin.y + dy) }

        let first = newTouch()
        sa.touchBegan(first, at: at(0), time: 0)
        sa.touchMoved(first, to: at(-12), time: 0.016)
        sa.touchMoved(first, to: at(-30), time: 0.032)
        XCTAssertEqual(state.flick.preview?.text, "す")
        sa.touchCancelled(first)
        XCTAssertEqual(proxy.marked, "", "nothing is entered while a continuation may still come")

        await settle()
        XCTAssertEqual(proxy.marked, "す")
        XCTAssertNil(state.flick.preview)
        assertOneFingerTally()
        XCTAssertEqual(KeyTouchStats.cancelled, 1)
        XCTAssertEqual(KeyTouchStats.linked, 0)
    }

    /// A function key never fires from a cancelled touch, however far it moved
    func testCancelledFunctionKeyWithNoContinuationDoesNotFire() async throws {
        proxy.reset(before: "ab", after: "cd")
        let right = try key("cursor-right")
        let origin = center(right)
        let first = newTouch()
        right.touchBegan(first, at: origin, time: 0)
        right.touchMoved(first, to: CGPoint(x: origin.x, y: origin.y - 30), time: 0.016)
        right.touchCancelled(first)

        await settle()
        XCTAssertEqual(proxy.before, "ab")
        XCTAssertEqual(proxy.after, "cd")
        assertOneFingerTally()
    }
}

