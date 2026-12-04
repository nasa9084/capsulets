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
    /// 押されたキーの数（引き継いだタッチは数えない）
    private(set) static var touches = 0
    /// 押し始めたキーから離れ、ほかのキーの上（キーの外へ、キーの間のすき間より先）で指を離した回数。
    /// どれも押し始めたキーのタッチとして扱っている（フリックで隣のキーの上まで動かすと、ここに数える）
    private(set) static var endedOverOtherKey = 0
    /// 同時に押されていたキーの数の最大
    private(set) static var maxSimultaneous = 0
    /// iOS に取り消されたタッチの数
    private(set) static var cancelled = 0
    /// 取り消されたタッチの続きとして、新しいタッチを元のキーに引き継いだ数
    private(set) static var linked = 0
    private static var active = 0

    static func began() {
        touches += 1
        active += 1
        maxSimultaneous = max(maxSimultaneous, active)
    }

    static func ended(overOtherKey: Bool) {
        active = max(0, active - 1)
        if overOtherKey {
            endedOverOtherKey += 1
        }
    }

    static func cancelled(continued: Bool) {
        cancelled += 1
        if continued {
            linked += 1
        } else {
            active = max(0, active - 1)
        }
    }

    /// 閉じたときに呼ぶ。押されたキーがあれば 1 行書いて、数え直す
    static func flush() {
        defer {
            touches = 0
            endedOverOtherKey = 0
            maxSimultaneous = 0
            cancelled = 0
            linked = 0
            active = 0
        }
        guard touches > 0 else { return }
        KeyboardLog.add(
            "キーのタッチ: \(touches)回、ほかのキーの上で離した \(endedOverOtherKey)回（押し始めたキーとして扱った）、"
                + "同時に最大 \(maxSimultaneous)本、iOS に取り消された \(cancelled)回、取り消しのあと引き継いだ \(linked)回"
        )
    }
}

/// iOS が速く動く指のタッチを取り消し、同じ指を新しいタッチとして（隣のキーに）届けることがある。
/// 新しいタッチが、取り消された（または取り消されそうな）タッチの続きかどうかを決める（画面に依らないので、ユニットテストできる）
enum KeyTouchLink {
    /// 動いている指の様子（画面の座標）
    struct Motion: Equatable {
        /// 最後に届いた位置
        var point: CGPoint
        /// その時刻（タッチの時刻、秒）
        var time: TimeInterval
        /// 速さ（pt/秒）
        var velocity: CGVector
    }

    /// 取り消しと新しいタッチの時刻の差の上限（どちらが先に届いてもよい）
    static let maxGap: TimeInterval = 0.05
    /// 指の位置の予想から、新しいタッチまでの距離の上限。
    /// 指の太さから、別の指がここまで近くに触れることはまずない
    static let maxDistance: CGFloat = 30
    /// 予想に使う時間の上限（古い速さで遠くまで予想しすぎない）
    static let maxPrediction: TimeInterval = 0.05

    enum Decision: Equatable {
        /// 続きとみなす（予想位置からの距離 pt）
        case link(distance: CGFloat)
        /// 別の指とみなす
        case separate(reason: String)
    }

    /// moving: 元のタッチの最後の様子。newPoint / newTime: 新しいタッチ
    static func decide(moving: Motion, newPoint: CGPoint, newTime: TimeInterval) -> Decision {
        let elapsed = newTime - moving.time
        guard elapsed <= maxGap + maxPrediction, elapsed >= -maxGap else {
            return .separate(reason: "時刻が離れている")
        }
        let ahead = min(max(elapsed, 0), maxPrediction)
        let predicted = CGPoint(
            x: moving.point.x + moving.velocity.dx * ahead,
            y: moving.point.y + moving.velocity.dy * ahead
        )
        let toPredicted = hypot(newPoint.x - predicted.x, newPoint.y - predicted.y)
        let toLast = hypot(newPoint.x - moving.point.x, newPoint.y - moving.point.y)
        let distance = min(toPredicted, toLast)
        guard distance <= maxDistance else {
            return .separate(reason: "\(Int(distance))pt 離れている")
        }
        return .link(distance: distance)
    }
}

/// キーのタッチの引き継ぎ役（すべてのキーで 1 つ）。
/// 取り消しと新しいタッチは、どちらが先に届くこともある（新しいタッチが先に届くことが多い）ので、
/// 先に届いた方を少しだけ待たせて、もう一方が来たら結び付ける
@MainActor
enum KeyTouchCoordinator {
    private final class WeakView {
        weak var view: KeyTouchView?
        init(_ view: KeyTouchView) { self.view = view }
    }

    /// いまタッチを持っているキー（取り消しを待っているものを含む）
    private static var views: [WeakView] = []

    static func register(_ view: KeyTouchView) {
        views.removeAll { $0.view == nil || $0.view === view }
        views.append(WeakView(view))
    }

    static func unregister(_ view: KeyTouchView) {
        views.removeAll { $0.view == nil || $0.view === view }
    }

    /// 新しいタッチの近くに、取り消された（取り消しを待っている）か、まだ動いている別のキーのタッチがあれば、それを返す
    static func candidate(for newView: KeyTouchView, at point: CGPoint, time: TimeInterval) -> (KeyTouchView, KeyTouchLink.Decision)? {
        var best: (KeyTouchView, KeyTouchLink.Decision, CGFloat)?
        for weak in views {
            guard let view = weak.view, view !== newView, view.canBeContinued, let motion = view.motion else { continue }
            let decision = KeyTouchLink.decide(moving: motion, newPoint: point, newTime: time)
            if case .link(let distance) = decision, distance < (best?.2 ?? .infinity) {
                best = (view, decision, distance)
            } else if best == nil, case .separate = decision,
                      hypot(point.x - motion.point.x, point.y - motion.point.y) < 50 {
                // 近くだが結び付けなかった。判断を残すために返す
                best = (view, decision, .infinity)
            }
        }
        return best.map { ($0.0, $0.1) }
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
    /// 指の最後の様子（画面の座標）。引き継ぎの判断に使う
    private(set) var motion: KeyTouchLink.Motion?

    /// このキーのタッチの状態
    private enum Mode {
        case idle
        /// 自分のタッチを扱っている
        case own
        /// 新しいタッチが届いたが、近くのキー（target）のタッチの続きかもしれないので、まだ何もしていない
        case pending(target: KeyTouchView, lastPoint: CGPoint, ended: Bool)
        /// 自分のタッチは、ほかのキー（target）のタッチの続きとして、そのキーに渡している
        case forwarding(target: KeyTouchView)
        /// 自分のタッチは iOS に取り消された。続きのタッチが来るかもしれないので、少しだけ待っている
        case awaitingContinuation
        /// 取り消されたあと、ほかのキーに届いた新しいタッチを、自分のタッチの続きとして受けている
        case continued
    }

    private var mode: Mode = .idle

    /// ほかのキーに届いた新しいタッチを、このキーのタッチの続きにできるか
    var canBeContinued: Bool {
        switch mode {
        case .own, .awaitingContinuation: true
        default: false
        }
    }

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

    private func updateMotion(_ touch: UITouch) {
        let point = touch.location(in: nil)
        var velocity = CGVector.zero
        if let motion, touch.timestamp > motion.time {
            let dt = touch.timestamp - motion.time
            velocity = CGVector(dx: (point.x - motion.point.x) / dt, dy: (point.y - motion.point.y) / dt)
        }
        motion = KeyTouchLink.Motion(point: point, time: touch.timestamp, velocity: velocity)
    }

    private func reset() {
        tracking = nil
        motion = nil
        mode = .idle
        pendingFollowerView = nil
        KeyTouchCoordinator.unregister(self)
    }

    // MARK: - 自分のタッチ

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // 前のタッチの終わりが届かなかったときも、次のタッチを受けられるようにする
        if let tracking, tracking.phase == .ended || tracking.phase == .cancelled {
            KeyboardLog.add("キー（\(kind)）: 前のタッチの終わりが届いていなかったので、記録を捨てた")
            reset()
            onCancelled()
        }
        guard tracking == nil, case .idle = mode, let touch = touches.first else { return }
        tracking = touch
        start = touch.location(in: self)
        startTime = touch.timestamp
        let windowPoint = touch.location(in: nil)
        if let (target, decision) = KeyTouchCoordinator.candidate(for: self, at: windowPoint, time: touch.timestamp) {
            switch decision {
            case .link(let distance):
                if target.continueWith(self) {
                    // 元のタッチはもう取り消されていた（取り消しが先に届いた）。すぐに結び付ける
                    mode = .forwarding(target: target)
                    KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、取り消されたキー（\(target.kind)）の続きにした（\(Int(distance))pt）")
                    return
                }
                // 元のタッチの取り消しがまだ届いていない。少しだけ待つ（その間、このキーは何もしない）
                mode = .pending(target: target, lastPoint: windowPoint, ended: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + KeyTouchLink.maxGap) { [weak self] in
                    self?.pendingTimedOut()
                }
                return
            case .separate(let reason):
                KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチは、近くのキー（\(target.kind)）とは別の指とみなした（\(reason)）")
            }
        }
        beginOwn(touch)
    }

    private func beginOwn(_ touch: UITouch) {
        mode = .own
        updateMotion(touch)
        KeyTouchCoordinator.register(self)
        KeyTouchStats.began()
        onBegan(start)
    }

    /// 待っている間に、元のキーの取り消しが来なかった。別の指として、このキーで扱う
    private func pendingTimedOut() {
        guard case .pending(let target, let lastPoint, let ended) = mode, let tracking else { return }
        KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチは、キー（\(target.kind)）の取り消しが来なかったので、別の指とみなした")
        beginOwn(tracking)
        let local = convert(lastPoint, from: nil)
        if ended {
            finishOwn(at: local)
        } else {
            onMoved(local, isInside(local))
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        let windowPoint = tracking.location(in: nil)
        switch mode {
        case .own:
            updateMotion(tracking)
            let point = tracking.location(in: self)
            onMoved(point, isInside(point))
        case .pending(let target, _, _):
            mode = .pending(target: target, lastPoint: windowPoint, ended: false)
        case .forwarding(let target):
            target.continuationMoved(to: windowPoint)
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        let windowPoint = tracking.location(in: nil)
        switch mode {
        case .own:
            finishOwn(at: tracking.location(in: self))
        case .pending(let target, _, _):
            // 待っている間に指が離れた。取り消しが来るかもしれないので、決まるまで待つ
            mode = .pending(target: target, lastPoint: windowPoint, ended: true)
        case .forwarding(let target):
            reset()
            target.continuationEnded(at: windowPoint)
        default:
            reset()
        }
    }

    private func finishOwn(at point: CGPoint) {
        reset()
        // キーの間のすき間（6pt）より外で離したら、ほかのキーの上とみなす
        KeyTouchStats.ended(overOtherKey: !bounds.insetBy(dx: -KeyboardView.spacing, dy: -KeyboardView.spacing).contains(point))
        onEnded(point, isInside(point))
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        switch mode {
        case .own:
            let point = tracking.location(in: self)
            let distance = Int(hypot(point.x - start.x, point.y - start.y))
            let duration = Int((ProcessInfo.processInfo.systemUptime - startTime) * 1000)
            self.tracking = nil
            if let follower = KeyTouchCoordinator.pendingFollower(of: self) {
                // 新しいタッチが先に届いていた。それをこのキーのタッチの続きにする
                KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）→ キー（\(follower.kind)）の新しいタッチを続きにした")
                KeyTouchStats.cancelled(continued: true)
                mode = .continued
                follower.confirmLink(to: self)
                return
            }
            // 続きが来るかもしれないので、少しだけ待つ。来なければ、何も入れずに終える
            KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）")
            mode = .awaitingContinuation
            DispatchQueue.main.asyncAfter(deadline: .now() + KeyTouchLink.maxGap + KeyTouchLink.maxPrediction) { [weak self] in
                guard let self, case .awaitingContinuation = self.mode else { return }
                KeyTouchStats.cancelled(continued: false)
                self.reset()
                self.onCancelled()
            }
        case .forwarding(let target):
            // 続きのタッチも取り消された。元のキーも何も入れずに終える
            reset()
            target.continuationCancelled()
        default:
            reset()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // 画面から外れたときは、タッチの終わりが届かないことがあるので、記録だけ捨てる
        if window == nil {
            reset()
        }
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }

    // MARK: - 引き継ぎ（ほかのキーから呼ばれる）

    /// 新しいタッチ（follower）が、このキーの取り消しを待っているか
    fileprivate var pendingFollowerView: KeyTouchView?

    /// 取り消しを待っているこのキーに、新しいタッチを続けてよいか。よければ続けて受ける
    func continueWith(_ follower: KeyTouchView) -> Bool {
        guard case .awaitingContinuation = mode else {
            // まだ取り消されていない。取り消しが来たら結び付けられるよう、覚えておく
            pendingFollowerView = follower
            return false
        }
        KeyTouchStats.cancelled(continued: true)
        mode = .continued
        return true
    }

    /// 取り消されたキー（target）の続きになるのを待っているか
    func isPending(on target: KeyTouchView) -> Bool {
        if case .pending(let pendingTarget, _, _) = mode {
            return pendingTarget === target
        }
        return false
    }

    /// 取り消しが来て、結び付けが決まった（follower 側）
    func confirmLink(to target: KeyTouchView) {
        guard case .pending(let pendingTarget, let lastPoint, let ended) = mode, pendingTarget === target else { return }
        KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、キー（\(target.kind)）の続きにした（新しいタッチが先に届いた）")
        mode = .forwarding(target: target)
        if ended {
            reset()
            target.continuationEnded(at: lastPoint)
        } else {
            target.continuationMoved(to: lastPoint)
        }
    }

    func continuationMoved(to windowPoint: CGPoint) {
        guard case .continued = mode else { return }
        let point = convert(windowPoint, from: nil)
        onMoved(point, isInside(point))
    }

    func continuationEnded(at windowPoint: CGPoint) {
        guard case .continued = mode else { return }
        finishOwn(at: convert(windowPoint, from: nil))
    }

    func continuationCancelled() {
        guard case .continued = mode else { return }
        reset()
        onCancelled()
    }
}

extension KeyTouchCoordinator {
    /// 取り消されたキー（target）を待っている新しいタッチ
    static func pendingFollower(of target: KeyTouchView) -> KeyTouchView? {
        defer { target.pendingFollowerView = nil }
        // 待っていたタッチが、もう別の指として扱われていたら結び付けない
        guard let follower = target.pendingFollowerView, follower.isPending(on: target) else { return nil }
        return follower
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
