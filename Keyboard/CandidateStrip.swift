import SwiftUI
import UIKit

/// 候補の欄（キーの上の 1 行）。タッチの扱いは UIKit で行う。
///
/// SwiftUI のジェスチャーで作っていたときは、本物のキーボード拡張機能の中でだけ、欄の上半分（キーボードの上端から約 17pt）を
/// 押しても反応しなかった。タッチ自体はこの拡張機能の画面（UIKit のビュー）まで届いていて、取り消されてもいないのに、
/// SwiftUI のジェスチャーが始まらなかった（テスト用のふつうのアプリの中では起きない）。
/// UIKit のビューで直接タッチを受ければ、届いたタッチはすべて扱える。
struct CandidateStrip: UIViewRepresentable {
    /// 出す候補（クリップボードのボタンを出すときは空）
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

    /// クリップボードのボタンの番号
    static let clipboardIndex = -1
    /// 指が横にこれより動いたら、タップではなく横スクロールとみなす
    static let tapTolerance: CGFloat = 14
    /// 縦の動きは、スクロールではないので大目に見る（欄の高さくらいまで）。指は押すときに縦にずれやすい
    static let verticalTolerance: CGFloat = 34
    /// 欄の背景。iOS が描くパネルが透けて見える、目では分からない薄さの灰色。
    /// シミュレータではほぼ透明（0.001）でもタッチは届いたが、実機のキーボードでは透明な所のタッチが届かないという報告があるので、
    /// 念のため、届くとされる濃さ（0.01）より少し濃くしておく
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
        // 触れたらすぐに候補に色を付ける（既定では、スクロールかどうか見分けるために少し待ってから届く）
        scrollView.delaysContentTouches = false
        // 指が横に動いてスクロールが始まったら、候補へのタッチは取り消す（スクロールでは選ばない）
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
            // 候補が変わったら先頭に戻す
            scrollView.setContentOffset(.zero, animated: false)
        }
    }

    /// タッチが始まったときの一覧（離すまでに一覧が入れ替わっても、同じ候補を選ぶため）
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

/// 候補を並べ、タッチを受ける中身。指を置いた候補を覚え、ほとんど動かずに離したら選ぶ
final class CandidateStripContent: UIView {
    weak var strip: CandidateStripView?

    /// 候補 1 つ分。読み上げ（テストも使う）は文字の部分だけを 1 つの要素にする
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

    /// 画面から外れたときは、タッチの終わりが届かないことがあるので、記録を捨てる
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
        // 押している途中で一覧が変わっても、タッチの記録（trace）はそのまま残す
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

    /// 並べ直して、全体の幅を返す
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

    /// 欄に見えている候補だけを読み上げ（とテスト）の対象にする（SwiftUI で作っていたときと同じ）。
    /// 欄の外にはみ出している候補は、スクロールして見えるようになってから対象になる
    func updateAccessibility(visible: CGRect) {
        for cell in cells {
            let isVisible = cell.frame.minX >= visible.minX - 0.5 && cell.frame.maxX <= visible.maxX + 0.5
            if cell.label.accessibilityElementsHidden == isVisible {
                cell.label.accessibilityElementsHidden = !isVisible
            }
        }
    }

    // MARK: - 押している候補の色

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

    // MARK: - タッチ

    /// 1 回のタッチの記録。候補の文字はここで覚えるだけで、ログには書かない（書くのは何番目かだけ）
    private struct Trace {
        var touch: UITouch
        var startTime: TimeInterval
        var delay: TimeInterval
        var start: CGPoint
        /// 欄の中の位置（スクロールに左右されない。ログ用）
        var startInStrip: CGPoint
        var maxMoved: CGFloat = 0
        /// 横・縦それぞれに動いた最大の距離（タップかどうかを決める）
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
        // 上下は欄の高さいっぱいまで押せる
        cells.first { $0.frame.minX <= point.x && point.x < $0.frame.maxX }?.index
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // 前のタッチの終わり（離した・取り消された）が届かなかったときに、記録が残ったままになって、
        // それ以降のタッチをすべて無視することがないようにする（指がもう離れていれば、記録を捨てる）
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

    /// 1 回のタッチを 1 行で書く。候補の文字は書かず、何番目かだけを書く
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
