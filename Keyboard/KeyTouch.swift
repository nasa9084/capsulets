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
    /// Enter a clearly moved flick that iOS cancelled and that no new touch continued (see KeyTouchView.commitsCancelledFlick)
    var commitsCancelledFlick = false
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
        view.commitsCancelledFlick = commitsCancelledFlick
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
    /// Number of touches currently held by keys (a cancelled touch waiting for its continuation still counts as one)
    private(set) static var active = 0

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

    /// A touch was dropped without an end (its end never arrived, or the key left the screen)
    static func abandoned() {
        active = max(0, active - 1)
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
    /// How far a cancelled flick must have moved to be entered when no continuation comes (well past FlickKey.threshold, 16pt)
    static let cancelledFlickDistance: CGFloat = 24
    /// Whether a cancelled touch that clearly moved is entered in its last direction when no continuation comes (flick keys only;
    /// a function key must not fire from a cancelled touch)
    var commitsCancelledFlick = false

    /// The UIKit touch this key follows (kept to notice a touch whose end never arrived)
    private var tracking: UITouch?
    /// The identity of the touch the logic follows (the UITouch, or a stand-in object in unit tests)
    private var trackingID: ObjectIdentifier?
    private var start: CGPoint = .zero
    private var startTime: TimeInterval = 0
    /// The finger's last state (screen coordinates). Used for the hand-over decision.
    /// While another key forwards the continuation of this key's touch, it is updated from that key's touch
    private(set) var motion: KeyTouchLink.Motion?

    /// State of this key's touch
    private enum Mode {
        case idle
        /// Handling its own touch
        case own
        /// A new touch arrived, but it may be the continuation of a nearby key's (target) touch, so nothing has been done yet
        case pending(target: KeyTouchView, lastPoint: CGPoint, lastTime: TimeInterval, ended: Bool)
        /// Its own touch is being handed to another key (target) as that key's continuation
        case forwarding(target: KeyTouchView)
        /// Its own touch (or the touch continuing it) was cancelled by iOS. Waiting briefly in case a continuation touch arrives
        case awaitingContinuation
        /// After being cancelled, it is receiving a new touch that arrived at another key (follower) as the continuation of its own touch
        case continued
    }

    private var mode: Mode = .idle
    /// The key forwarding the continuation of this key's touch (only in .continued)
    private weak var follower: KeyTouchView?
    /// Invalidates timers of an earlier wait (a key can wait again before the earlier timer fires)
    private var waitGeneration = 0

    /// Whether a new touch that arrived at another key can become the continuation of this key's touch.
    /// This includes .continued: iOS can cancel the touch that continues this key as well (the finger is still moving fast),
    /// and re-deliver the same finger again as yet another new touch
    var canBeContinued: Bool {
        switch mode {
        case .own, .awaitingContinuation, .continued: true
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

    private func updateMotion(_ point: CGPoint, time: TimeInterval) {
        var velocity = CGVector.zero
        if let motion, time > motion.time {
            let dt = time - motion.time
            velocity = CGVector(dx: (point.x - motion.point.x) / dt, dy: (point.y - motion.point.y) / dt)
        }
        motion = KeyTouchLink.Motion(point: point, time: time, velocity: velocity)
    }

    private func reset() {
        tracking = nil
        trackingID = nil
        motion = nil
        mode = .idle
        pendingFollowerView = nil
        follower = nil
        KeyTouchCoordinator.unregister(self)
    }

    /// Drop the current touch without entering anything (its end will never arrive). Keeps the touch tally balanced
    private func abandon() {
        switch mode {
        case .own, .continued:
            KeyTouchStats.abandoned()
        case .awaitingContinuation:
            KeyTouchStats.cancelled(continued: false)
        case .forwarding(let target):
            reset()
            target.continuationCancelled(by: self)
            return
        default:
            break
        }
        reset()
    }

    // MARK: - UIKit entry points

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Make sure the next touch can be received even if the end of the previous touch never arrived
        if let tracking, tracking.phase == .ended || tracking.phase == .cancelled {
            KeyboardLog.add("キー（\(kind)）: 前のタッチの終わりが届いていなかったので、記録を捨てた")
            abandon()
            onCancelled()
        }
        guard tracking == nil, let touch = touches.first else { return }
        if touchBegan(ObjectIdentifier(touch), at: touch.location(in: nil), time: touch.timestamp) {
            tracking = touch
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        touchMoved(ObjectIdentifier(tracking), to: tracking.location(in: nil), time: tracking.timestamp)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        touchEnded(ObjectIdentifier(tracking), at: tracking.location(in: nil), time: tracking.timestamp)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tracking, touches.contains(tracking) else { return }
        touchCancelled(ObjectIdentifier(tracking))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // When removed from the screen, the end of a touch may never arrive, so discard only the record
        if window == nil {
            abandon()
        }
    }

    override func accessibilityActivate() -> Bool {
        onActivate()
        return true
    }

    // MARK: - Touch logic (window coordinates; called by the UIKit entry points above, and directly by unit tests)

    /// A new touch landed on this key. Returns whether this key follows it
    @discardableResult
    func touchBegan(_ id: ObjectIdentifier, at windowPoint: CGPoint, time: TimeInterval) -> Bool {
        guard trackingID == nil else { return false }
        switch mode {
        case .idle:
            break
        case .awaitingContinuation, .continued:
            // iOS re-delivered the cancelled finger on this same key
            return resumeOwn(id, at: windowPoint, time: time)
        default:
            return false
        }
        trackingID = id
        start = convert(windowPoint, from: nil)
        startTime = time
        if let (target, decision) = KeyTouchCoordinator.candidate(for: self, at: windowPoint, time: time) {
            switch decision {
            case .link(let distance):
                if target.continueWith(self) {
                    // The original touch was already cancelled (the cancel arrived first). Link them right away
                    mode = .forwarding(target: target)
                    KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、取り消されたキー（\(target.kind)）の続きにした（\(Int(distance))pt）")
                    target.continuationMoved(by: self, to: windowPoint, time: time)
                    return true
                }
                // The original touch's cancel has not arrived yet. Wait briefly (this key does nothing in the meantime)
                mode = .pending(target: target, lastPoint: windowPoint, lastTime: time, ended: false)
                waitGeneration += 1
                let generation = waitGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + KeyTouchLink.maxGap) { [weak self] in
                    guard let self, self.waitGeneration == generation else { return }
                    self.pendingTimedOut()
                }
                return true
            case .separate(let reason):
                KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチは、近くのキー（\(target.kind)）とは別の指とみなした（\(reason)）")
            }
        }
        beginOwn(at: windowPoint, time: time)
        return true
    }

    /// The new touch on this key continues this key's own cancelled touch. Keep the original start (and so the flick direction)
    private func resumeOwn(_ id: ObjectIdentifier, at windowPoint: CGPoint, time: TimeInterval) -> Bool {
        guard let motion, case .link(let distance) = KeyTouchLink.decide(moving: motion, newPoint: windowPoint, newTime: time) else {
            return false
        }
        // In .continued the forwarding key's later events are ignored from now on (follower is cleared)
        KeyTouchStats.cancelled(continued: true)
        KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、取り消されたキー（\(kind)）の続きにした（\(Int(distance))pt）")
        follower = nil
        trackingID = id
        mode = .own
        updateMotion(windowPoint, time: time)
        let point = convert(windowPoint, from: nil)
        onMoved(point, isInside(point))
        return true
    }

    func touchMoved(_ id: ObjectIdentifier, to windowPoint: CGPoint, time: TimeInterval) {
        guard trackingID == id else { return }
        switch mode {
        case .own:
            updateMotion(windowPoint, time: time)
            let point = convert(windowPoint, from: nil)
            onMoved(point, isInside(point))
        case .pending(let target, _, _, _):
            mode = .pending(target: target, lastPoint: windowPoint, lastTime: time, ended: false)
        case .forwarding(let target):
            target.continuationMoved(by: self, to: windowPoint, time: time)
        default:
            break
        }
    }

    func touchEnded(_ id: ObjectIdentifier, at windowPoint: CGPoint, time: TimeInterval) {
        guard trackingID == id else { return }
        switch mode {
        case .own:
            finishOwn(at: convert(windowPoint, from: nil))
        case .pending(let target, _, _, _):
            // The finger lifted while waiting. A cancel may still come, so wait until it is decided
            mode = .pending(target: target, lastPoint: windowPoint, lastTime: time, ended: true)
        case .forwarding(let target):
            reset()
            target.continuationEnded(by: self, at: windowPoint)
        default:
            reset()
        }
    }

    func touchCancelled(_ id: ObjectIdentifier) {
        guard trackingID == id else { return }
        switch mode {
        case .own:
            let last = motion.map { convert($0.point, from: nil) } ?? start
            let distance = Int(hypot(last.x - start.x, last.y - start.y))
            let duration = Int((ProcessInfo.processInfo.systemUptime - startTime) * 1000)
            tracking = nil
            trackingID = nil
            if let next = KeyTouchCoordinator.pendingFollower(of: self) {
                // The new touch had arrived first. Make it the continuation of this key's touch
                KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）→ キー（\(next.kind)）の新しいタッチを続きにした")
                link(next)
                return
            }
            // A continuation may come, so wait briefly. If none comes, finish without entering anything
            KeyboardLog.add("⚠️ キー（\(kind)）のタッチが iOS に取り消された（\(distance)pt 動いた、\(duration)ms）")
            awaitContinuation()
        case .forwarding(let target):
            // The continuation touch was cancelled too. The original key waits for yet another continuation
            reset()
            target.continuationCancelled(by: self)
        default:
            reset()
        }
    }

    private func beginOwn(at windowPoint: CGPoint, time: TimeInterval) {
        mode = .own
        updateMotion(windowPoint, time: time)
        KeyTouchCoordinator.register(self)
        KeyTouchStats.began()
        onBegan(start)
    }

    /// While waiting, the original key's cancel never came. Treat it as a different finger and handle it at this key
    private func pendingTimedOut() {
        guard case .pending(let target, let lastPoint, let lastTime, let ended) = mode, trackingID != nil else { return }
        KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチは、キー（\(target.kind)）の取り消しが来なかったので、別の指とみなした")
        beginOwn(at: lastPoint, time: lastTime)
        let local = convert(lastPoint, from: nil)
        if ended {
            finishOwn(at: local)
        } else {
            onMoved(local, isInside(local))
        }
    }

    private func finishOwn(at point: CGPoint) {
        reset()
        // If it lifted beyond the gap between keys (6pt), treat it as over another key
        KeyTouchStats.ended(overOtherKey: !bounds.insetBy(dx: -KeyboardView.spacing, dy: -KeyboardView.spacing).contains(point))
        onEnded(point, isInside(point))
    }

    /// Wait briefly for a new touch that continues this key's cancelled touch. If none comes, finish without entering anything
    private func awaitContinuation() {
        mode = .awaitingContinuation
        follower = nil
        waitGeneration += 1
        let generation = waitGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + KeyTouchLink.maxGap + KeyTouchLink.maxPrediction) { [weak self] in
            guard let self, self.waitGeneration == generation, case .awaitingContinuation = self.mode else { return }
            self.finishWithoutContinuation()
        }
    }

    /// No continuation came. A flick that had clearly moved is entered in its last direction
    /// (an up-flick from the top row ends above the keys, where a re-delivered touch reaches no key and nothing adopts it).
    /// A short or ambiguous cancelled touch enters nothing
    private func finishWithoutContinuation() {
        let last = motion.map { convert($0.point, from: nil) }
        let startPoint = start
        KeyTouchStats.cancelled(continued: false)
        reset()
        if commitsCancelledFlick, let last, hypot(last.x - startPoint.x, last.y - startPoint.y) >= Self.cancelledFlickDistance {
            KeyboardLog.add("キー（\(kind)）: 取り消しのあと続きが来なかったので、最後に動いた方向で入力した（\(Int(hypot(last.x - startPoint.x, last.y - startPoint.y)))pt）")
            onEnded(last, isInside(last))
        } else {
            onCancelled()
        }
    }

    /// Make the touch waiting on this key (next) its continuation
    private func link(_ next: KeyTouchView) {
        KeyTouchStats.cancelled(continued: true)
        mode = .continued
        follower = next
        next.confirmLink(to: self)
    }

    // MARK: - Hand-over (called from other keys)

    /// Whether the new touch (follower) is waiting for this key's cancel
    fileprivate var pendingFollowerView: KeyTouchView?

    /// Whether a new touch may continue this key, which is awaiting a cancel. If so, receive it as the continuation
    func continueWith(_ next: KeyTouchView) -> Bool {
        guard case .awaitingContinuation = mode else {
            // Not cancelled yet. Remember it so they can be linked when the cancel arrives
            pendingFollowerView = next
            return false
        }
        KeyTouchStats.cancelled(continued: true)
        mode = .continued
        follower = next
        return true
    }

    /// Whether it is waiting to become the continuation of the cancelled key (target)
    func isPending(on target: KeyTouchView) -> Bool {
        if case .pending(let pendingTarget, _, _, _) = mode {
            return pendingTarget === target
        }
        return false
    }

    /// The cancel arrived and the link was decided (follower side)
    func confirmLink(to target: KeyTouchView) {
        guard case .pending(let pendingTarget, let lastPoint, let lastTime, let ended) = mode, pendingTarget === target else { return }
        KeyboardLog.add("引き継ぎ: キー（\(kind)）の新しいタッチを、キー（\(target.kind)）の続きにした（新しいタッチが先に届いた）")
        waitGeneration += 1
        mode = .forwarding(target: target)
        if ended {
            reset()
            target.continuationEnded(by: self, at: lastPoint)
        } else {
            target.continuationMoved(by: self, to: lastPoint, time: lastTime)
        }
    }

    func continuationMoved(by sender: KeyTouchView, to windowPoint: CGPoint, time: TimeInterval) {
        guard case .continued = mode, follower === sender else { return }
        updateMotion(windowPoint, time: time)
        let point = convert(windowPoint, from: nil)
        onMoved(point, isInside(point))
    }

    func continuationEnded(by sender: KeyTouchView, at windowPoint: CGPoint) {
        guard case .continued = mode, follower === sender else { return }
        finishOwn(at: convert(windowPoint, from: nil))
    }

    /// iOS cancelled the touch that was continuing this key's touch. The finger is usually still moving and is re-delivered once more
    func continuationCancelled(by sender: KeyTouchView) {
        guard case .continued = mode, follower === sender else { return }
        follower = nil
        if let next = KeyTouchCoordinator.pendingFollower(of: self) {
            KeyboardLog.add("⚠️ キー（\(kind)）の続きのタッチ（キー（\(sender.kind)））も iOS に取り消された → キー（\(next.kind)）の新しいタッチを続きにした")
            link(next)
            return
        }
        KeyboardLog.add("⚠️ キー（\(kind)）の続きのタッチ（キー（\(sender.kind)））も iOS に取り消された")
        awaitContinuation()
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
