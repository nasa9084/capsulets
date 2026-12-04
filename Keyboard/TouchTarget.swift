import SwiftUI
import UIKit

/// A transparent view that handles the pressable area with UIKit (the button's appearance is drawn with SwiftUI, and this is overlaid on top).
///
/// In the real keyboard extension, touching the band about 17pt from the top of the keyboard does not start SwiftUI gestures (including Button).
/// The touch itself arrives, so pressable things placed in this band should receive touches with UIKit, using this or something like CandidateStrip.
/// See docs/keyboard-notes.md for details. Confirmed by the extension-e2e tests
struct TouchTarget: UIViewRepresentable {
    let identifier: String
    /// The name read aloud
    let label: String
    /// True while a finger is touching (to change the appearance)
    @Binding var isPressed: Bool
    let action: () -> Void

    func makeUIView(context: Context) -> TouchTargetView {
        TouchTargetView()
    }

    func updateUIView(_ view: TouchTargetView, context: Context) {
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = label
        view.action = action
        view.onPressedChange = { pressed in
            if isPressed != pressed {
                isPressed = pressed
            }
        }
    }
}

final class TouchTargetView: UIView {
    var action: () -> Void = {}
    var onPressedChange: (Bool) -> Void = { _ in }

    /// Slack on the outside for treating a lift as "inside the area"
    private static let slop: CGFloat = 24
    private var tracking: UITouch?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func isInside(_ touch: UITouch) -> Bool {
        bounds.insetBy(dx: -Self.slop, dy: -Self.slop).contains(touch.location(in: self))
    }

    private func finish() {
        tracking = nil
        onPressedChange(false)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Make sure the next touch can be received even if the end of the previous touch never arrived
        if let tracking, tracking.phase == .ended || tracking.phase == .cancelled {
            finish()
        }
        guard tracking == nil, let touch = touches.first else { return }
        tracking = touch
        onPressedChange(true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        onPressedChange(isInside(tracking))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        let inside = isInside(tracking)
        finish()
        if inside {
            action()
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        finish()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // When removed from the screen, the end of a touch may never arrive, so discard only the record (the screen is gone, so do not restore the appearance)
        if window == nil {
            tracking = nil
        }
    }

    override func accessibilityActivate() -> Bool {
        action()
        return true
    }
}
