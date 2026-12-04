import SwiftUI
import UIKit

/// The candidate strip (the single row above the keys). Touches are handled with UIKit.
///
/// When this was built with SwiftUI gestures, only inside the real keyboard extension, pressing the upper half of the strip (about 17pt from the top of the keyboard)
/// did not respond. The touch itself reached this extension's screen (a UIKit view) and was not cancelled,
/// yet the SwiftUI gesture never began (this does not happen in an ordinary test app).
/// Receiving touches directly in a UIKit view lets us handle every touch that arrives.
struct CandidateStrip: UIViewRepresentable {
    /// The candidates to show (empty when the clipboard button is shown)
    let items: [String]
    let showsClipboard: Bool
    let accent: Color
    let onSelect: (Int) -> Void
    let onClipboard: () -> Void

    func makeUIView(context: Context) -> CandidateStripView {
        CandidateStripView()
    }

    func updateUIView(_ view: CandidateStripView, context: Context) {
        view.onSelect = onSelect
        view.onClipboard = onClipboard
        view.accent = UIColor(accent)
        view.update(items: items, showsClipboard: showsClipboard)
    }
}

final class CandidateStripView: UIView, UIScrollViewDelegate {
    var onSelect: (Int) -> Void = { _ in }
    var onClipboard: () -> Void = {}
    var accent: UIColor = .systemBlue

    /// Index of the clipboard button
    static let clipboardIndex = -1
    /// If the finger moves sideways more than this, treat it as a horizontal scroll rather than a tap
    static let tapTolerance: CGFloat = 14
    /// Be lenient about vertical movement, since it is not scrolling (up to about the strip's height). Fingers tend to drift vertically when pressing
    static let verticalTolerance: CGFloat = 34
    /// The strip's background. A gray so faint it is invisible to the eye, letting the panel iOS draws show through.
    /// In the simulator, touches arrived even at near-transparent (0.001), but there are reports that touches on transparent areas do not arrive on real keyboards,
    /// so to be safe it is slightly denser than the level reported to work (0.01)
    static let touchableBackground = UIColor(white: 0.5, alpha: 0.02)

    private let scrollView = UIScrollView()
    private let content = CandidateStripContent()
    private var items: [String] = []
    private var showsClipboard = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = Self.touchableBackground
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        scrollView.alwaysBounceHorizontal = false
        // Color the candidate as soon as it is touched (by default, delivery is delayed a little to tell whether it is a scroll)
        scrollView.delaysContentTouches = false
        // If the finger moves sideways and scrolling begins, cancel the touch on the candidate (scrolling does not select)
        scrollView.canCancelContentTouches = true
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.delegate = self
        scrollView.addSubview(content)
        addSubview(scrollView)
        content.strip = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(items newItems: [String], showsClipboard newShowsClipboard: Bool) {
        guard newItems != items || newShowsClipboard != showsClipboard else { return }
        let firstChanged = newItems.first != items.first
        items = newItems
        showsClipboard = newShowsClipboard
        content.reload(items: items, showsClipboard: showsClipboard)
        setNeedsLayout()
        layoutIfNeeded()
        if firstChanged {
            // When the candidates change, go back to the start
            scrollView.setContentOffset(.zero, animated: false)
        }
    }

    /// The list at the time the touch began (so that the same candidate is selected even if the list is replaced before release)
    var currentItems: [String] { showsClipboard ? [] : items }
    var isShowingClipboard: Bool { showsClipboard }

    override func layoutSubviews() {
        super.layoutSubviews()
        scrollView.frame = bounds
        let width = content.layout(height: bounds.height)
        content.frame = CGRect(x: 0, y: 0, width: width, height: bounds.height)
        scrollView.contentSize = CGSize(width: width, height: bounds.height)
        content.updateAccessibility(visible: scrollView.bounds)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        content.updateAccessibility(visible: scrollView.bounds)
    }
}

/// The content that lays out the candidates and receives touches. It remembers the candidate the finger landed on, and selects it if released with almost no movement
final class CandidateStripContent: UIView {
    weak var strip: CandidateStripView?

    /// One candidate. For accessibility (which tests also use), only the text part is exposed as a single element
    private final class Cell {
        let index: Int
        let label = UILabel()
        let icon: UIImageView?
        let highlight = CALayer()
        var frame: CGRect = .zero

        init(index: Int, text: String, isClipboard: Bool) {
            self.index = index
            label.text = text
            label.numberOfLines = 1
            if isClipboard {
                label.font = .systemFont(ofSize: 15)
                label.textColor = .secondaryLabel
                let image = UIImageView(image: UIImage(systemName: "doc.on.clipboard"))
                image.tintColor = .secondaryLabel
                image.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 15)
                icon = image
                label.accessibilityIdentifier = "candidate-clipboard"
            } else {
                label.font = .systemFont(ofSize: 18)
                label.textColor = .label
                icon = nil
                label.accessibilityIdentifier = "candidate-\(index)"
            }
            label.isAccessibilityElement = true
            label.accessibilityTraits = .button
            highlight.cornerRadius = 6
            highlight.backgroundColor = UIColor.clear.cgColor
        }
    }

    private var cells: [Cell] = []

    /// When removed from the screen, the end of a touch may never arrive, so discard the record
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            trace = nil
            pressed = nil
        }
    }
    private static let cellPadding: CGFloat = 12
    private static let minCellWidth: CGFloat = 44
    private static let edgePadding: CGFloat = 4

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reload(items: [String], showsClipboard: Bool) {
        // Keep the touch record (trace) as is even if the list changes mid-press
        for cell in cells {
            cell.label.removeFromSuperview()
            cell.icon?.removeFromSuperview()
            cell.highlight.removeFromSuperlayer()
        }
        if showsClipboard {
            cells = [Cell(index: CandidateStripView.clipboardIndex, text: "クリップボードを入力", isClipboard: true)]
        } else {
            cells = items.enumerated().map { Cell(index: $0.offset, text: $0.element, isClipboard: false) }
        }
        for cell in cells {
            layer.addSublayer(cell.highlight)
            if let icon = cell.icon {
                addSubview(icon)
            }
            addSubview(cell.label)
        }
        pressed = nil
    }

    /// Lay out again and return the total width
    func layout(height: CGFloat) -> CGFloat {
        var x = Self.edgePadding
        for cell in cells {
            let labelSize = cell.label.sizeThatFits(CGSize(width: CGFloat.greatestFiniteMagnitude, height: height))
            let iconSize = cell.icon.map { $0.sizeThatFits(CGSize(width: height, height: height)) } ?? .zero
            let gap: CGFloat = cell.icon == nil ? 0 : 6
            let contentWidth = iconSize.width + gap + labelSize.width
            let width = max(Self.minCellWidth, contentWidth + Self.cellPadding * 2)
            cell.frame = CGRect(x: x, y: 0, width: width, height: height)
            var contentX = x + (width - contentWidth) / 2
            if let icon = cell.icon {
                icon.frame = CGRect(x: contentX, y: (height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height)
                contentX += iconSize.width + gap
            }
            cell.label.frame = CGRect(
                x: contentX, y: (height - labelSize.height) / 2, width: labelSize.width, height: labelSize.height
            )
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            cell.highlight.frame = cell.frame
            CATransaction.commit()
            x += width
        }
        return x + Self.edgePadding
    }

    /// Make only the candidates visible in the strip targets of accessibility (and tests) (same as when this was built with SwiftUI).
    /// Candidates overflowing the strip become targets after they are scrolled into view
    func updateAccessibility(visible: CGRect) {
        for cell in cells {
            let isVisible = cell.frame.minX >= visible.minX - 0.5 && cell.frame.maxX <= visible.maxX + 0.5
            if cell.label.accessibilityElementsHidden == isVisible {
                cell.label.accessibilityElementsHidden = !isVisible
            }
        }
    }

    // MARK: - Color of the pressed candidate

    private var pressed: Int? {
        didSet {
            guard pressed != oldValue else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let color = (strip?.accent ?? .systemBlue).withAlphaComponent(0.3).cgColor
            for cell in cells {
                cell.highlight.backgroundColor = cell.index == pressed ? color : UIColor.clear.cgColor
            }
            CATransaction.commit()
        }
    }

    // MARK: - Touch

    /// The record of one touch. The candidate's text is only remembered here and never written to the log (only its index is)
    private struct Trace {
        var touch: UITouch
        var startTime: TimeInterval
        var delay: TimeInterval
        var start: CGPoint
        /// Position within the strip (unaffected by scrolling; for the log)
        var startInStrip: CGPoint
        var maxMoved: CGFloat = 0
        /// The maximum distance moved horizontally and vertically (decides whether it is a tap)
        var maxDX: CGFloat = 0
        var maxDY: CGFloat = 0

        mutating func move(to point: CGPoint) {
            maxMoved = max(maxMoved, hypot(point.x - start.x, point.y - start.y))
            maxDX = max(maxDX, abs(point.x - start.x))
            maxDY = max(maxDY, abs(point.y - start.y))
        }

        var isTap: Bool {
            maxDX < CandidateStripView.tapTolerance && maxDY < CandidateStripView.verticalTolerance
        }
        var index: Int?
        var items: [String]
    }

    private var trace: Trace?

    private func cellIndex(at point: CGPoint) -> Int? {
        // Vertically, it can be pressed across the full height of the strip
        cells.first { $0.frame.minX <= point.x && point.x < $0.frame.maxX }?.index
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // If the end of the previous touch (release or cancel) never arrived, the record could stay behind
        // and cause every later touch to be ignored, so prevent that (if the finger is already up, discard the record)
        if let current = trace, current.touch.phase == .ended || current.touch.phase == .cancelled
            || current.touch.view !== self {
            KeyboardLog.add("候補の欄: 前のタッチの終わりが届いていなかったので、記録を捨てた")
            trace = nil
            pressed = nil
        }
        guard trace == nil, let touch = touches.first, let strip else { return }
        let point = touch.location(in: self)
        let index = cellIndex(at: point)
        trace = Trace(
            touch: touch,
            startTime: touch.timestamp,
            delay: max(0, ProcessInfo.processInfo.systemUptime - touch.timestamp),
            start: point,
            startInStrip: touch.location(in: strip),
            index: index,
            items: strip.currentItems
        )
        pressed = index
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var current = trace, touches.contains(current.touch) else { return }
        let point = current.touch.location(in: self)
        current.move(to: point)
        trace = current
        pressed = current.isTap ? current.index : nil
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard var current = trace, touches.contains(current.touch), let strip else { return }
        let point = current.touch.location(in: self)
        current.move(to: point)
        trace = nil
        pressed = nil
        let duration = current.touch.timestamp - current.startTime
        let items = strip.currentItems
        let outcome: String
        if !current.isTap {
            outcome = "なぞった（スクロール扱い）"
        } else if current.index == CandidateStripView.clipboardIndex {
            if strip.isShowingClipboard {
                outcome = "クリップボードを入力"
                strip.onClipboard()
            } else {
                outcome = "離す前にクリップボードのボタンが消えたので、何もしない"
            }
        } else if let index = current.index,
                  let target = CandidateTouch.resolvePressedCandidate(oldItems: current.items, oldIndex: index, newItems: items) {
            outcome = target == index ? "選択" : "選択（一覧が変わったので、同じ候補の\(target)番目）"
            log(current, duration: duration, listChanged: items != current.items, outcome: outcome)
            strip.onSelect(target)
            return
        } else if current.index == nil {
            outcome = "候補のない所なので、何もしない"
        } else {
            outcome = "離す前に候補が一覧から消えたので、何もしない"
        }
        log(current, duration: duration, listChanged: items != current.items, outcome: outcome)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let current = trace, touches.contains(current.touch), let strip else { return }
        trace = nil
        pressed = nil
        let duration = ProcessInfo.processInfo.systemUptime - current.startTime
        log(
            current, duration: duration, listChanged: strip.currentItems != current.items,
            outcome: "途中で取り消された（スクロールか iOS がタッチを引き取った）"
        )
    }

    /// Write one touch on one line. The candidate's text is not written, only its index
    private func log(_ trace: Trace, duration: TimeInterval, listChanged: Bool, outcome: String) {
        let target: String
        if let index = trace.index {
            target = index == CandidateStripView.clipboardIndex ? "クリップボード" : "候補\(index)/\(trace.items.count)"
        } else {
            target = "候補なし"
        }
        KeyboardLog.add(
            "候補の欄のタッチ: \(target)（x\(Int(trace.startInStrip.x)), y\(Int(trace.startInStrip.y))）"
                + " 移動\(Int(trace.maxMoved))pt \(Int(duration * 1000))ms 届くまで\(Int(trace.delay * 1000))ms"
                + (listChanged ? " 途中で一覧が変わった" : "") + " → \(outcome)"
        )
    }
}
