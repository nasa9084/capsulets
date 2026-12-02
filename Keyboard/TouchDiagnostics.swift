import UIKit

// 一時的な調査用（マージしない）。キーボードの大きさ・セーフエリアと、ウインドウに届いたタッチを
// accessibility の要素（identifier: keyboard-debug）に書いて、E2E のログから読めるようにする
final class TouchSpy: UIGestureRecognizer {
    static var touches: [String] = []
    weak var target2: UIView?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            let w = touch.location(in: nil)
            let v = target2.map { touch.location(in: $0) } ?? .zero
            let hit = touch.view.map { String(describing: type(of: $0)) } ?? "nil"
            Self.touches.append("w(\(Int(w.x)),\(Int(w.y)))v(\(Int(v.x)),\(Int(v.y)))\(hit)")
            if Self.touches.count > 120 { Self.touches.removeFirst() }
        }
        // 失敗にせず、指を離すか取り消されるまで見続ける
    }

    private var phase = ""

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        phase = "E"
        Self.touches.append("E[\(otherStates())]")
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        phase = "C"
        Self.touches.append("C[\(otherStates())]")
        state = .failed
    }

    override func reset() {
        if phase.isEmpty {
            Self.touches.append("R[\(otherStates())]")
        }
        phase = ""
        super.reset()
    }

    private func otherStates() -> String {
        (view?.gestureRecognizers ?? []).filter { $0 !== self }.map { "\(String(describing: type(of: $0)).prefix(12)):\($0.state.rawValue)" }
            .joined(separator: ",")
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

enum TouchDiagnostics {
    static func describe(_ controller: UIViewController, host: UIView?) -> String {
        let view = controller.view!
        var parts: [String] = []
        parts.append("b=\(view.bounds.size) inWin=\(view.convert(view.bounds, to: nil))")
        parts.append("sa=\(view.safeAreaInsets) lm=\(view.layoutMargins)")
        if let host { parts.append("host=\(host.frame) hsa=\(host.safeAreaInsets)") }
        if let window = view.window {
            parts.append("win=\(window.bounds) wsa=\(window.safeAreaInsets) wcls=\(type(of: window)) screen=\(window.screen.bounds)")
            parts.append("wgr=\(window.gestureRecognizers?.map { "\(type(of: $0))" } ?? [])")
        }
        var chain: [String] = []
        var current: UIView? = view
        while let v = current {
            chain.append("\(type(of: v))\(v.frame)")
            current = v.superview
        }
        parts.append("chain=\(chain.joined(separator: " < "))")
        parts.append("touches=\(TouchSpy.touches.joined(separator: " "))")
        return parts.joined(separator: " | ")
    }
}
