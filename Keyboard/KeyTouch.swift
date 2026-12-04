import SwiftUI
import UIKit

/// キーのタッチを UIKit で受ける、キーと同じ大きさの透明なビュー（キーの見た目は SwiftUI で描き、その上に重ねる）。
///
/// SwiftUI のジェスチャーで受けていたときは、実機でフリックの途中の指が隣のキーのジェスチャーに渡ることがあった
/// （「さ」を右にフリックしたのに隣の削除キーが動く、「あ」を左にフリックしたのにキーボードが閉じる、「お」が「と」になる）。
/// UIKit では、タッチは指を置いたビューのものになり、指を離すまで変わらない。キーごとにこのビューを置けば、
/// フリックがどこまで伸びても、押し始めたキーだけがそのタッチを扱う。別々のキーを押す 2 本の指も、それぞれのキーが受ける。
///
/// 位置は、このビュー（＝キー）の左上を原点とする座標で渡す
struct KeyTouchSurface: UIViewRepresentable {
    /// テストと読み上げから見える名前
    let identifier: String?
    let label: String
    var traits: UIAccessibilityTraits = []
    /// ログに出すキーの種類（文字は出さない）
    let kind: String
    let began: (CGPoint) -> Void
    /// 指が動いた位置と、それがキーの中か
    var moved: (CGPoint, Bool) -> Void = { _, _ in }
    /// 指を離した位置と、それがキーの中（少しはみ出しても中とみなす）か
    let ended: (CGPoint, Bool) -> Void
    var cancelled: () -> Void = {}
    /// 読み上げ（VoiceOver）でダブルタップしたとき
    let activate: () -> Void

    func makeUIView(context: Context) -> KeyTouchView {
        KeyTouchView()
    }

    func updateUIView(_ view: KeyTouchView, context: Context) {
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = label
        view.accessibilityTraits = traits
        view.kind = kind
        view.onBegan = began
        view.onMoved = moved
        view.onEnded = ended
        view.onCancelled = cancelled
        view.onActivate = activate
    }
}

/// キーのタッチの集計。キーボードを閉じるたびに 1 行にまとめて KeyboardLog に書く（文字は書かない）。
/// 1 回分のログで、タッチが押し始めたキーに付いたままか（隣のキーに取られていないか）を確かめられるようにする
enum KeyTouchStats {
    /// 押されたキーの数
    private(set) static var touches = 0
    /// 押し始めたキーから離れ、ほかのキーの上（キーの外へ、キーの間のすき間より先）で指を離した回数。
    /// どれも押し始めたキーのタッチとして扱っている（フリックで隣のキーの上まで動かすと、ここに数える）
    private(set) static var endedOverOtherKey = 0
    /// 同時に押されていたキーの数の最大
    private(set) static var maxSimultaneous = 0
    /// iOS に取り消されたタッチの数
    private(set) static var cancelled = 0
    private static var active = 0
    /// 最後に取り消されたタッチ（画面の位置と時刻）。その指がすぐ別のキーを押し直したかを見るため
    private static var lastCancel: (point: CGPoint, time: TimeInterval)?

    static func began(at point: CGPoint, time: TimeInterval, kind: String) {
        touches += 1
        active += 1
        maxSimultaneous = max(maxSimultaneous, active)
        if let lastCancel {
            let distance = hypot(point.x - lastCancel.point.x, point.y - lastCancel.point.y)
            let elapsed = time - lastCancel.time
            if elapsed < 0.3, distance < 40 {
                // 同じ指が、取り消されたあとに新しいタッチとして届いた可能性が高い（UIKit に移しても起きるなら、次に調べること）
                KeyboardLog.add("⚠️ 取り消されたタッチのすぐ近くで、キー（\(kind)）が押し直された（\(Int(distance))pt、\(Int(elapsed * 1000))ms 後）")
            }
            self.lastCancel = nil
        }
    }

    static func ended(overOtherKey: Bool) {
        active = max(0, active - 1)
        if overOtherKey {
            endedOverOtherKey += 1
        }
    }

    static func cancelled(at point: CGPoint, time: TimeInterval) {
        active = max(0, active - 1)
        cancelled += 1
        lastCancel = (point, time)
    }

    /// 閉じたときに呼ぶ。押されたキーがあれば 1 行書いて、数え直す
    static func flush() {
        defer {
            touches = 0
            endedOverOtherKey = 0
            maxSimultaneous = 0
            cancelled = 0
            active = 0
        }
        guard touches > 0 else { return }
        KeyboardLog.add(
            "キーのタッチ: \(touches)回、ほかのキーの上で離した \(endedOverOtherKey)回（押し始めたキーとして扱った）、"
                + "同時に最大 \(maxSimultaneous)本、iOS に取り消された \(cancelled)回"
        )
    }
}

final class KeyTouchView: UIView {
    var kind = ""
    var onBegan: (CGPoint) -> Void = { _ in }
    var onMoved: (CGPoint, Bool) -> Void = { _, _ in }
    var onEnded: (CGPoint, Bool) -> Void = { _, _ in }
    var onCancelled: () -> Void = {}
    var onActivate: () -> Void = {}

    /// 指を離したときに「キーの中」とみなす、外側へのゆとり
    static let slop: CGFloat = 24

    private var tracking: UITouch?
    private var start: CGPoint = .zero
    private var startTime: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // 1 つのキーは 1 本の指だけを扱う（別のキーを押す指は、そのキーが受ける）
        isMultipleTouchEnabled = false
        isAccessibilityElement = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func isInside(_ point: CGPoint) -> Bool {
        bounds.insetBy(dx: -Self.slop, dy: -Self.slop).contains(point)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // 前のタッチの終わりが届かなかったときも、次のタッチを受けられるようにする
        if let tracking, tracking.phase == .ended || tracking.phase == .cancelled {
            KeyboardLog.add("キー（\(kind)）: 前のタッチの終わりが届いていなかったので、記録を捨てた")
            self.tracking = nil
            onCancelled()
        }
        guard tracking == nil, let touch = touches.first else { return }
        tracking = touch
        start = touch.location(in: self)
        startTime = touch.timestamp
        KeyTouchStats.began(at: touch.location(in: nil), time: touch.timestamp, kind: kind)
        onBegan(start)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        let point = tracking.location(in: self)
        onMoved(point, isInside(point))
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        let point = tracking.location(in: self)
        self.tracking = nil
        // キーの間のすき間（6pt）より外で離したら、ほかのキーの上とみなす
        KeyTouchStats.ended(overOtherKey: !bounds.insetBy(dx: -KeyboardView.spacing, dy: -KeyboardView.spacing).contains(point))
        onEnded(point, isInside(point))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        // ふつうは起きない（iOS がタッチを引き取ったとき）。原因を調べられるよう、文字は書かずに残す
        let point = tracking.location(in: self)
        let distance = Int(hypot(point.x - start.x, point.y - start.y))
        let duration = Int((ProcessInfo.processInfo.systemUptime - startTime) * 1000)
        KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）")
        KeyTouchStats.cancelled(at: tracking.location(in: nil), time: ProcessInfo.processInfo.systemUptime)
        self.tracking = nil
        onCancelled()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 画面から外れたときは、タッチの終わりが届かないことがあるので、記録だけ捨てる
        if window == nil {
            tracking = nil
        }
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }
}

/// 押している間だけ色を変える、タップのキー（機能キー・空白・゛゜小など）
struct PressKey<Content: View>: View {
    let color: Color
    let pressedColor: Color
    var textColor = Color.primary
    let identifier: String?
    let accessibilityLabel: String
    var kind = "機能キー"
    let action: () -> Void
    @ViewBuilder let content: Content

    @State private var isPressed = false

    var body: some View {
        KeyFace(color: isPressed ? pressedColor : color) {
            content
        }
        .foregroundStyle(textColor)
        .accessibilityHidden(true)
        .overlay {
            KeyTouchSurface(
                identifier: identifier,
                label: accessibilityLabel,
                traits: .button,
                kind: kind,
                began: { _ in isPressed = true },
                moved: { _, inside in
                    if isPressed != inside {
                        isPressed = inside
                    }
                },
                ended: { _, inside in
                    isPressed = false
                    if inside {
                        action()
                    }
                },
                cancelled: { isPressed = false },
                activate: action
            )
        }
    }
}
