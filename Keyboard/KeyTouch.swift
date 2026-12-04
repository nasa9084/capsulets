import SwiftUI
import UIKit

/// A transparent view the same size as a key that receives the key's touches with UIKit (the key's appearance is drawn with SwiftUI, and this is overlaid on top).
///
/// When touches were received with SwiftUI gestures, on real devices a finger in the middle of a flick could be handed to a neighboring key's gesture
/// (flicking "さ" to the right moved the neighboring delete key, flicking "あ" to the left closed the keyboard, "お" became "と").
/// In UIKit a touch belongs to the view where the finger landed and does not change until the finger lifts. With one such view per key,
/// however far the flick extends, only the key where the press began handles that touch. Two fingers pressing different keys are each received by their own key.
///
/// Positions are passed in coordinates whose origin is the top-left of this view (that is, the key)
struct KeyTouchSurface: UIViewRepresentable {
    /// The name visible to tests and accessibility
    let identifier: String?
    let label: String
    var traits: UIAccessibilityTraits = []
    /// The kind of key written to the log (never the character)
    let kind: String
    let began: (CGPoint) -> Void
    /// The position where the finger moved, and whether it is inside the key
    var moved: (CGPoint, Bool) -> Void = { _, _ in }
    /// The position where the finger lifted, and whether it is inside the key (slightly outside still counts as inside)
    let ended: (CGPoint, Bool) -> Void
    var cancelled: () -> Void = {}
    /// On a double-tap with accessibility (VoiceOver)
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

/// Tally of key touches. Each time the keyboard closes, it is summarized in one line and written to KeyboardLog (characters are not written).
/// This lets one log entry confirm whether touches stayed with the key where they began (and were not taken by a neighboring key)
enum KeyTouchStats {
    /// Number of keys pressed (touches handed over are not counted)
    private(set) static var touches = 0
    /// Number of times the finger moved away from the key where it began and lifted over another key (outside the key, beyond the gap between keys).
    /// All are still handled as touches of the key where they began (flicking over a neighboring key is counted here)
    private(set) static var endedOverOtherKey = 0
    /// Maximum number of keys pressed at the same time
    private(set) static var maxSimultaneous = 0
    /// Number of touches cancelled by iOS
    private(set) static var cancelled = 0
    /// Number of times a new touch was handed over to the original key as the continuation of a cancelled touch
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

    /// Call when closing. If any keys were pressed, write one line, then reset the counts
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

/// iOS sometimes cancels the touch of a fast-moving finger and delivers the same finger as a new touch (on a neighboring key).
/// Decide whether a new touch is the continuation of a cancelled (or about-to-be-cancelled) touch (independent of the screen, so it can be unit tested)
enum KeyTouchLink {
    /// State of a moving finger (screen coordinates)
    struct Motion: Equatable {
        /// The last position that arrived
        var point: CGPoint
        /// Its time (the touch's timestamp, in seconds)
        var time: TimeInterval
        /// Speed (pt/second)
        var velocity: CGVector
    }

    /// Upper bound on the time difference between the cancel and the new touch (either may arrive first)
    static let maxGap: TimeInterval = 0.05
    /// Upper bound on the distance from the predicted finger position to the new touch.
    /// Given the width of a finger, another finger is very unlikely to touch this close
    static let maxDistance: CGFloat = 30
    /// Upper bound on the time used for prediction (do not over-extrapolate far with an old speed)
    static let maxPrediction: TimeInterval = 0.05

    enum Decision: Equatable {
        /// Treat as a continuation (distance in pt from the predicted position)
        case link(distance: CGFloat)
        /// Treat as a different finger
        case separate(reason: String)
    }

    /// moving: the last state of the original touch. newPoint / newTime: the new touch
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

/// The coordinator that hands touches over between keys (one for all keys).
/// Either the cancel or the new touch may arrive first (the new touch often arrives first),
/// so make whichever arrives first wait briefly, and link them when the other arrives
@MainActor
enum KeyTouchCoordinator {
    private final class WeakView {
        weak var view: KeyTouchView?
        init(_ view: KeyTouchView) { self.view = view }
    }

    /// Keys currently holding a touch (including those waiting for a cancel)
    private static var views: [WeakView] = []

    static func register(_ view: KeyTouchView) {
        views.removeAll { $0.view == nil || $0.view === view }
        views.append(WeakView(view))
    }

    static func unregister(_ view: KeyTouchView) {
        views.removeAll { $0.view == nil || $0.view === view }
    }

    /// If there is a touch near the new touch on another key that was cancelled (is awaiting a cancel) or is still moving, return it
    static func candidate(for newView: KeyTouchView, at point: CGPoint, time: TimeInterval) -> (KeyTouchView, KeyTouchLink.Decision)? {
        var best: (KeyTouchView, KeyTouchLink.Decision, CGFloat)?
        for weak in views {
            guard let view = weak.view, view !== newView, view.canBeContinued, let motion = view.motion else { continue }
            let decision = KeyTouchLink.decide(moving: motion, newPoint: point, newTime: time)
            if case .link(let distance) = decision, distance < (best?.2 ?? .infinity) {
                best = (view, decision, distance)
            } else if best == nil, case .separate = decision,
                      hypot(point.x - motion.point.x, point.y - motion.point.y) < 50 {
                // Nearby but not linked. Return it so the decision can be logged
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

    /// Slack on the outside for treating a lift as "inside the key"
    static let slop: CGFloat = 24

    private var tracking: UITouch?
    private var start: CGPoint = .zero
    private var startTime: TimeInterval = 0
    /// The finger's last state (screen coordinates). Used for the hand-over decision
    private(set) var motion: KeyTouchLink.Motion?

    /// State of this key's touch
    private enum Mode {
        case idle
        /// Handling its own touch
        case own
        /// A new touch arrived, but it may be the continuation of a nearby key's (target) touch, so nothing has been done yet
        case pending(target: KeyTouchView, lastPoint: CGPoint, ended: Bool)
        /// Its own touch is being handed to another key (target) as that key's continuation
        case forwarding(target: KeyTouchView)
        /// Its own touch was cancelled by iOS. Waiting briefly in case a continuation touch arrives
        case awaitingContinuation
        /// After being cancelled, it is receiving a new touch that arrived at another key as the continuation of its own touch
        case continued
    }

    private var mode: Mode = .idle

    /// Whether a new touch that arrived at another key can become the continuation of this key's touch
    var canBeContinued: Bool {
        switch mode {
        case .own, .awaitingContinuation: true
        default: false
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        // One key handles only one finger (a finger pressing another key is received by that key)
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

    // MARK: - Own touch

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Make sure the next touch can be received even if the end of the previous touch never arrived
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
                    // The original touch was already cancelled (the cancel arrived first). Link them right away
                    mode = .forwarding(target: target)
                    KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、取り消されたキー（\(target.kind)）の続きにした（\(Int(distance))pt）")
                    return
                }
                // The original touch's cancel has not arrived yet. Wait briefly (this key does nothing in the meantime)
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

    /// While waiting, the original key's cancel never came. Treat it as a different finger and handle it at this key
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
            // The finger lifted while waiting. A cancel may still come, so wait until it is decided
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
        // If it lifted beyond the gap between keys (6pt), treat it as over another key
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
                // The new touch had arrived first. Make it the continuation of this key's touch
                KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）→ キー（\(follower.kind)）の新しいタッチを続きにした")
                KeyTouchStats.cancelled(continued: true)
                mode = .continued
                follower.confirmLink(to: self)
                return
            }
            // A continuation may come, so wait briefly. If none comes, finish without entering anything
            KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）")
            mode = .awaitingContinuation
            DispatchQueue.main.asyncAfter(deadline: .now() + KeyTouchLink.maxGap + KeyTouchLink.maxPrediction) { [weak self] in
                guard let self, case .awaitingContinuation = self.mode else { return }
                KeyTouchStats.cancelled(continued: false)
                self.reset()
                self.onCancelled()
            }
        case .forwarding(let target):
            // The continuation touch was cancelled too. The original key also finishes without entering anything
            reset()
            target.continuationCancelled()
        default:
            reset()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // When removed from the screen, the end of a touch may never arrive, so discard only the record
        if window == nil {
            reset()
        }
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }

    // MARK: - Hand-over (called from other keys)

    /// Whether the new touch (follower) is waiting for this key's cancel
    fileprivate var pendingFollowerView: KeyTouchView?

    /// Whether a new touch may continue this key, which is awaiting a cancel. If so, receive it as the continuation
    func continueWith(_ follower: KeyTouchView) -> Bool {
        guard case .awaitingContinuation = mode else {
            // Not cancelled yet. Remember it so they can be linked when the cancel arrives
            pendingFollowerView = follower
            return false
        }
        KeyTouchStats.cancelled(continued: true)
        mode = .continued
        return true
    }

    /// Whether it is waiting to become the continuation of the cancelled key (target)
    func isPending(on target: KeyTouchView) -> Bool {
        if case .pending(let pendingTarget, _, _) = mode {
            return pendingTarget === target
        }
        return false
    }

    /// The cancel arrived and the link was decided (follower side)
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
    /// The new touch waiting for the cancelled key (target)
    static func pendingFollower(of target: KeyTouchView) -> KeyTouchView? {
        defer { target.pendingFollowerView = nil }
        // If the waiting touch has already been handled as a different finger, do not link
        guard let follower = target.pendingFollowerView, follower.isPending(on: target) else { return nil }
        return follower
    }
}

/// A tap key that changes color only while pressed (function keys, space, ゛゜小, and so on)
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
