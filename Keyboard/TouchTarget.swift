import SwiftUI
import UIKit

/// 押せる範囲を UIKit で受け持つ、透明なビュー（ボタンの見た目は SwiftUI で描き、その上に重ねて使う）。
///
/// 本物のキーボード拡張機能では、キーボードの上端から約 17pt の帯に触れても、SwiftUI のジェスチャー（Button を含む）が始まらない。
/// タッチ自体は届いているので、この帯に置く押せるものは、これか CandidateStrip のように UIKit でタッチを受ける。
/// くわしくは docs/keyboard-notes.md。extension-e2e のテストで確かめている
struct TouchTarget: UIViewRepresentable {
    let identifier: String
    /// 読み上げる名前
    let label: String
    /// 指が触れている間 true（見た目を変えるため）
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

    /// 指を離したときに「範囲の中」とみなす、外側へのゆとり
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
        // 前のタッチの終わりが届かなかったときも、次のタッチを受けられるようにする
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
        // 画面から外れたときは、タッチの終わりが届かないことがあるので、記録だけ捨てる（画面はもうないので見た目は戻さない）
        if window == nil {
            tracking = nil
        }
    }

    override func accessibilityActivate() -> Bool {
        action()
        return true
    }
}
