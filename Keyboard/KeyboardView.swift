import SwiftUI
import UIKit

/// キーボード全体。上が変換候補、下が 5 列 × 4 段のキー
struct KeyboardView: View {
    @ObservedObject var state: KeyboardState

    static let coordinateSpace = "keyboard"

    static let candidateBarHeight: CGFloat = 34
    static let keyHeight: CGFloat = 50
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 4
    static let totalHeight: CGFloat = candidateBarHeight + keyHeight * 4 + spacing * 3 + padding * 2
    /// これより横に広い画面（iPhone Duo の内側の画面など）では、キーボードを狭めて左右どちらかや中央に寄せる
    static let wideThreshold: CGFloat = 600
    /// 広い画面でのキーボードの幅（大きめの iPhone と同じくらい）
    static let wideWidth: CGFloat = 440

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width > Self.wideThreshold
            content(isWide: isWide)
                .frame(width: isWide ? Self.wideWidth : geometry.size.width)
                .frame(maxWidth: .infinity, alignment: state.wideAlignment.alignment)
        }
        .frame(height: Self.totalHeight)
        // iOS がキーボードを指定より高くしたときも、上にすき間を作らず上端にそろえる
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private func content(isWide: Bool) -> some View {
        Group {
            if state.isCandidatePanelOpen {
                CandidatePanel(state: state)
            } else if state.isEmojiVisible {
                EmojiPicker(state: state, model: state.emoji)
            } else {
                keys(isWide: isWide)
            }
        }
        .frame(height: Self.totalHeight)
        .coordinateSpace(name: Self.coordinateSpace)
        .overlay(alignment: .topLeading) {
            FlickBubble(model: state.flick)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .topLeading) {
            SnippetMenu(model: state.snippetMenu)
                .allowsHitTesting(false)
        }
        .environment(\.keyboardAccent, state.accent)
    }

    /// 変換候補とキー
    private func keys(isWide: Bool) -> some View {
        VStack(spacing: 0) {
            CandidateBar(state: state)
                .frame(height: Self.candidateBarHeight)
                // iOS が描くキーボードのパネルに溶け込ませ、キーとの境目に線を引く
                .overlay(alignment: .bottom) {
                    Divider().padding(.horizontal, Self.padding).allowsHitTesting(false)
                }
            GeometryReader { geometry in
                switch state.layout {
                case .flick:
                    let unit = (geometry.size.width - Self.spacing * 4) / 5
                    HStack(alignment: .top, spacing: Self.spacing) {
                        leftColumn(keyboardWidth: geometry.size.width + Self.padding * 2, unit: unit)
                            .frame(width: unit)
                        centerKeys.frame(width: unit * 3 + Self.spacing * 2)
                        rightColumn.frame(width: unit)
                    }
                case .qwerty:
                    QwertyKeys(state: state, width: geometry.size.width)
                }
            }
            .padding(Self.padding)
        }
    }

    // MARK: - 左の列（タブ切替・カーソル・キーボード切替と定型文）

    private func leftColumn(keyboardWidth: CGFloat, unit: CGFloat) -> some View {
        VStack(spacing: Self.spacing) {
            FunctionKey(label: .symbol("keyboard.chevron.compact.down")) { state.dismissKeyboard() }
                .accessibilityIdentifier("dismiss")
            FunctionKey(label: .symbol("arrow.left")) { state.moveCursor(-1) }
                .accessibilityIdentifier("cursor-left")
            // 押すと切り替わる先のタブ名を出す
            FunctionKey(label: .text(state.nextTab.title)) { state.switchTab() }
            GlobeKey(
                menu: state.snippetMenu,
                keyboardWidth: keyboardWidth,
                menuMinX: Self.padding + unit + Self.spacing,
                onTap: { state.toggleLayout() },
                onMenuOpen: { state.playSound(.function) },
                onSelect: { state.insertSnippet($0) }
            )
        }
    }

    // MARK: - 中央の 3 列（フリックキー）

    private var centerKeys: some View {
        VStack(spacing: Self.spacing) {
            switch state.tab {
            case .kana:
                ForEach(0..<3, id: \.self) { row in
                    keyRow(KanaTable.kanaRows[row]) { state.inputKana($0) }
                }
                HStack(spacing: Self.spacing) {
                    TapKey(label: "゛゜小") { state.modifyLastCharacter() }
                    FlickKey(labels: KanaTable.wa, flick: state.flick) { state.inputKana($0) }
                    FlickKey(labels: KanaTable.punctuation, title: "、。?!", flick: state.flick) { state.inputKana($0) }
                }
            case .english:
                ForEach(0..<3, id: \.self) { row in
                    // シフト中はキーの文字ごと大文字にする（押している間の表示も大文字になる）
                    let keys = KanaTable.englishRows[row].map { labels in
                        state.shift == .off ? labels : labels.map { $0.uppercased() }
                    }
                    keyRow(keys, showsAllLabels: true) { state.inputFlickEnglish($0) }
                }
                HStack(spacing: Self.spacing) {
                    Button {
                        state.toggleShift()
                    } label: {
                        Image(systemName: shiftSymbol).font(.system(size: 20))
                    }
                    .buttonStyle(KeyButtonStyle(color: KeyColor.normal, pressedColor: KeyColor.pressed))
                    .accessibilityIdentifier("shift")
                    FlickKey(labels: KanaTable.quotes, title: "'\"()", flick: state.flick) { state.inputDirect($0) }
                    FlickKey(labels: KanaTable.englishPunctuation, title: ".,?!", flick: state.flick) {
                        state.inputDirect($0)
                    }
                }
            case .number:
                ForEach(0..<3, id: \.self) { row in
                    keyRow(KanaTable.numberRows[row], showsFlickHints: true) { state.inputDirect($0) }
                }
                HStack(spacing: Self.spacing) {
                    FlickKey(labels: KanaTable.brackets, title: "()[]", flick: state.flick) { state.inputDirect($0) }
                    FlickKey(labels: KanaTable.zero, showsFlickHints: true, flick: state.flick) {
                        state.inputDirect($0)
                    }
                    FlickKey(labels: KanaTable.dots, title: ".,-/", flick: state.flick) { state.inputDirect($0) }
                }
            }
        }
    }

    private var shiftSymbol: String {
        switch state.shift {
        case .off: "shift"
        case .once: "shift.fill"
        case .locked: "capslock.fill"
        }
    }

    /// showsAllLabels: キーに全方向の文字を並べて出す（英字の "abc" など）
    private func keyRow(
        _ keys: [[String]], showsAllLabels: Bool = false, showsFlickHints: Bool = false,
        action: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: Self.spacing) {
            ForEach(keys, id: \.self) { labels in
                FlickKey(
                    labels: labels, title: showsAllLabels ? labels.joined() : nil,
                    showsFlickHints: showsFlickHints, flick: state.flick, action: action
                )
            }
        }
    }

    // MARK: - 右の列（削除・カーソル・空白・改行）

    private var rightColumn: some View {
        VStack(spacing: Self.spacing) {
            DeleteKey(
                flick: state.flick,
                onDelete: { state.delete() },
                onDeleteToLineStart: { state.deleteToLineStart() },
                onDeleteToLineEnd: { state.deleteToLineEnd() }
            )
            FunctionKey(label: .symbol("arrow.right")) { state.moveCursor(1) }
                .accessibilityIdentifier("cursor-right")
            FunctionKey(label: .text(state.isComposing ? "変換" : "空白")) { state.space() }
            FunctionKey(label: .text(state.isComposing ? "確定" : "改行"), isProminent: state.isComposing) {
                state.enter()
            }
        }
    }
}

// MARK: - 変換候補

struct CandidateBar: View {
    @ObservedObject var state: KeyboardState
    @Environment(\.keyboardAccent) private var accent
    /// いま指が触れている候補（クリップボードのボタンは clipboardIndex）
    @State private var pressed: Int?
    @State private var frames = FrameBox()
    /// 触れている間の記録（ログ用と、指を置いた候補を覚えておくため）
    @State private var trace = TouchTrace()
    /// 指が触れている間だけ true。iOS やスクロールに途中で取り消されたときも false に戻るので、取り消しを見分けられる
    @GestureState private var isTouching = false

    private static let space = "candidateBar"
    private static let clipboardIndex = -1
    /// 指がこれより動いたら、タップではなく横スクロールとみなす
    private static let tapTolerance: CGFloat = 14

    /// 欄の背景。キーボードの拡張機能では、ほとんど透明な所（色の濃さが 0.01 くらいより薄い所）に触れても、
    /// タッチがキーボードに届かないことがある。以前の 0.001 では、候補の文字の線の上しか反応しなかったと考えられる。
    /// 届くくらいの濃さにしつつ、iOS が描くパネルの色が透けて見えるよう、目では分からない薄さの灰色にする
    static let touchableBackground = Color(white: 0.5).opacity(0.02)

    /// 候補それぞれの位置。描き直しを起こさないよう、参照で持つ
    private final class FrameBox {
        var values: [Int: CGRect] = [:]
    }

    /// 1 回のタッチの記録。描き直しを起こさないよう、参照で持つ。
    /// 候補の文字はここで覚えるだけで、ログには書かない（書くのは何番目かだけ）
    private final class TouchTrace {
        /// タッチが始まった時刻（iOS がタッチを受けた時刻）。nil ならタッチ中ではない
        var startTime: Date?
        /// タッチが始まってから、この画面に届くまでの時間
        var delay: TimeInterval = 0
        var start: CGPoint = .zero
        var maxMoved: CGFloat = 0
        /// 指を置いた候補（クリップボードのボタンは clipboardIndex、候補のない所は nil）
        var index: Int?
        /// 指を置いたときの候補の一覧（離すまでに一覧が入れ替わっても、同じ候補を選ぶため）
        var items: [String] = []

        func reset() {
            startTime = nil
            maxMoved = 0
            index = nil
            items = []
        }
    }

    private var showsClipboard: Bool {
        state.barItems.isEmpty && !state.isComposing && state.canInsertClipboard
    }

    /// いま欄に出している候補（クリップボードのボタンを出しているときは空）
    private var currentItems: [String] {
        showsClipboard ? [] : state.barItems
    }

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    // 候補も補完もないときは、クリップボードの文字を入力するボタンを出す
                    if showsClipboard {
                        cell(Self.clipboardIndex) {
                            Label("クリップボードを入力", systemImage: "doc.on.clipboard")
                                .font(.system(size: 15))
                                .foregroundStyle(Color.secondary)
                        }
                    }
                    ForEach(Array(state.barItems.enumerated()), id: \.offset) { index, item in
                        cell(index) {
                            Text(item)
                                .font(.system(size: 18))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                        }
                        .id(index)
                    }
                }
                .padding(.horizontal, 4)
            }
            .background(Self.touchableBackground)
            // スクロールの中にボタンを置くと、指が少し動いただけでスクロール扱いになって押せないことがある。
            // そこでボタンは使わず、欄全体でタッチを受けて「ほとんど動かずに離したらタップ」と自分で判定する
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
                    .updating($isTouching) { _, touching, _ in
                        touching = true
                    }
                    .onChanged { value in
                        if trace.startTime == nil {
                            begin(value)
                        }
                        trace.maxMoved = max(trace.maxMoved, moved(value))
                        let target = trace.maxMoved < Self.tapTolerance ? trace.index : nil
                        if pressed != target {
                            pressed = target
                        }
                    }
                    .onEnded(finish)
            )
            .onChange(of: isTouching) { _, touching in
                guard !touching else { return }
                // 指を離したときは onEnded が先に記録を閉じる。閉じられないまま終わったら、途中で取り消された
                DispatchQueue.main.async {
                    if trace.startTime != nil {
                        cancel()
                    }
                }
            }
            .onChange(of: state.barItems.first) { _, _ in
                // 候補が変わったら先頭に戻す
                reader.scrollTo(0, anchor: .leading)
            }
        }
        .coordinateSpace(name: Self.space)
    }

    private func cell(_ index: Int, @ViewBuilder label: () -> some View) -> some View {
        label()
            .padding(.horizontal, 12)
            .frame(minWidth: 44, maxHeight: .infinity)
            // 触れている間は色を付けて、タッチが届いたことがわかるようにする
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(pressed == index ? accent.opacity(0.3) : Color.clear)
            )
            .accessibilityIdentifier(index == Self.clipboardIndex ? "candidate-clipboard" : "candidate-\(index)")
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.space))
            } action: { frame in
                frames.values[index] = frame
            }
    }

    // MARK: - タッチ

    private func begin(_ value: DragGesture.Value) {
        TouchSpy.touches.append("SB(\(Int(value.startLocation.x)),\(Int(value.startLocation.y)))")
        trace.startTime = value.time
        trace.delay = max(0, Date().timeIntervalSince(value.time))
        trace.start = value.startLocation
        trace.maxMoved = 0
        trace.items = currentItems
        trace.index = index(at: value.startLocation)
    }

    private func finish(_ value: DragGesture.Value) {
        if trace.startTime == nil {
            begin(value)
        }
        pressed = nil
        let distance = max(trace.maxMoved, moved(value))
        let duration = value.time.timeIntervalSince(trace.startTime ?? value.time)
        let items = currentItems
        let listChanged = items != trace.items
        let outcome: String
        if distance >= Self.tapTolerance {
            outcome = "なぞった（スクロール扱い）"
        } else if trace.index == Self.clipboardIndex {
            if showsClipboard {
                outcome = "クリップボードを入力"
                state.insertClipboard()
            } else {
                outcome = "離す前にクリップボードのボタンが消えたので、何もしない"
            }
        } else if trace.index == nil {
            outcome = "候補のない所なので、何もしない"
        } else if let index = trace.index,
                  let target = CandidateTouch.resolvePressedCandidate(oldItems: trace.items, oldIndex: index, newItems: items) {
            outcome = target == trace.index ? "選択" : "選択（一覧が変わったので、同じ候補の\(target)番目）"
            state.tapBarItem(target)
        } else {
            outcome = "離す前に候補が一覧から消えたので、何もしない"
        }
        TouchSpy.touches.append("SE")
        log(distance: distance, duration: duration, listChanged: listChanged, outcome: outcome)
        trace.reset()
    }

    /// iOS（画面の端などのジェスチャー）やスクロールが、指を離す前にタッチを引き取った
    private func cancel() {
        TouchSpy.touches.append("SC")
        pressed = nil
        let duration = Date().timeIntervalSince(trace.startTime ?? Date())
        log(
            distance: trace.maxMoved, duration: duration, listChanged: currentItems != trace.items,
            outcome: "途中で取り消された（iOS かスクロールがタッチを引き取った）"
        )
        trace.reset()
    }

    /// 1 回のタッチを 1 行で書く。候補の文字は書かず、何番目かだけを書く
    private func log(distance: CGFloat, duration: TimeInterval, listChanged: Bool, outcome: String) {
        let target: String
        if let index = trace.index {
            target = index == Self.clipboardIndex ? "クリップボード" : "候補\(index)/\(trace.items.count)"
        } else {
            target = "候補なし"
        }
        KeyboardLog.add(
            "候補の欄のタッチ: \(target)（x\(Int(trace.start.x)), y\(Int(trace.start.y))）"
                + " 移動\(Int(distance))pt \(Int(duration * 1000))ms 届くまで\(Int(trace.delay * 1000))ms"
                + (listChanged ? " 途中で一覧が変わった" : "") + " → \(outcome)"
        )
    }

    private func moved(_ value: DragGesture.Value) -> CGFloat {
        hypot(value.translation.width, value.translation.height)
    }

    /// その位置にある候補。上下は欄の高さいっぱいまで押せる
    private func index(at location: CGPoint) -> Int? {
        if showsClipboard {
            guard let frame = frames.values[Self.clipboardIndex] else { return nil }
            return frame.minX...frame.maxX ~= location.x ? Self.clipboardIndex : nil
        }
        return state.barItems.indices.first { index in
            guard let frame = frames.values[index] else { return false }
            return frame.minX...frame.maxX ~= location.x
        }
    }
}

/// 候補の欄のタッチの判定（画面に依らない部分。ユニットテストできるよう View の外に置く）
enum CandidateTouch {
    /// 指を置いたときの一覧の oldIndex 番目の候補が、離したときの一覧の何番目か。
    /// 一覧が変わっていなければそのまま。変わっていたら、同じ位置に同じ文字があればそこ、なければ同じ文字の最初の候補。
    /// 見つからない（離す前に一覧から消えた）ときと、oldIndex が一覧の外のときは nil
    static func resolvePressedCandidate(oldItems: [String], oldIndex: Int, newItems: [String]) -> Int? {
        guard oldItems.indices.contains(oldIndex) else { return nil }
        let item = oldItems[oldIndex]
        if newItems == oldItems {
            return oldIndex
        }
        if newItems.indices.contains(oldIndex), newItems[oldIndex] == item {
            return oldIndex
        }
        return newItems.firstIndex(of: item)
    }
}

// MARK: - キー

enum KeyColor {
    static let normal = dynamic(light: UIColor(white: 1, alpha: 1), dark: UIColor(white: 0.42, alpha: 1))
    static let function = dynamic(
        light: UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1), dark: UIColor(white: 0.27, alpha: 1)
    )
    /// 押している文字キー
    static let pressed = dynamic(
        light: UIColor(red: 0.62, green: 0.66, blue: 0.72, alpha: 1), dark: UIColor(white: 0.72, alpha: 1)
    )
    /// 押している機能キー（iOS 標準と同じく、明るくなる）
    static let functionPressed = dynamic(light: UIColor(white: 1, alpha: 1), dark: UIColor(white: 0.45, alpha: 1))

    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// キーの見た目（角丸の板と下の影）
struct KeyFace<Content: View>: View {
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(color)
            .shadow(color: .black.opacity(0.3), radius: 0, x: 0, y: 1)
            .overlay { content }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
    }
}

/// 押している最中のフリックキーの様子
struct FlickPreview: Equatable {
    /// キーの位置（キーボード全体の座標）
    var frame: CGRect
    /// 0: 中央, 1: 左, 2: 上, 3: 右, 4: 下
    var direction: Int
    /// 指を離すと入る文字
    var text: String
}

/// 押している最中のキーの様子を、重ねて描く表示（FlickBubble）に伝える。
/// キーボード全体を描き直さずに済むよう、KeyboardState とは別に持つ
final class FlickModel: ObservableObject {
    @Published var preview: FlickPreview?

    func update(_ next: FlickPreview?) {
        if preview != next {
            preview = next
        }
    }

    // MARK: - 途中で別のキーに移ったフリックの引き継ぎ

    /// フリックの元になるキーの情報
    struct Origin {
        var start: CGPoint
        var labels: [String]
        var frame: CGRect
        var action: (String) -> Void
    }

    private struct Last {
        var owner: UUID
        var origin: Origin
        var location: CGPoint
        var time: Date
    }

    /// 最後に動いたフリック（指を離すと消える）
    private var last: Last?
    /// フリック中のキー
    private var active: Set<UUID> = []
    /// 別のキーのフリックを引き継いでいるキーと、その元のキー
    private var adopted: [UUID: Origin] = [:]

    /// このタッチが、どのキーのフリックとして扱われるかを返す。
    /// フリックの途中で iOS がタッチを隣のキーに付け替えてしまうことがある（「お」のつもりが「と」になる）。
    /// 直前まで動いていた別のキーのフリックが終わっておらず、その指の位置から新しく始まったタッチなら、
    /// 元のキーのフリックの続きとして扱う
    func origin(owner: UUID, location: CGPoint, own: Origin) -> Origin {
        var result = adopted[owner] ?? own
        if adopted[owner] == nil, !active.contains(owner), let last, last.owner != owner {
            let elapsed = Date().timeIntervalSince(last.time)
            let gap = hypot(own.start.x - last.location.x, own.start.y - last.location.y)
            let moved = hypot(last.location.x - last.origin.start.x, last.location.y - last.origin.start.y)
            if elapsed < 0.3, Self.continues(gap: gap, moved: moved) {
                result = last.origin
                adopted[owner] = result
                active.remove(last.owner)
                adopted[last.owner] = nil
                KeyboardLog.add("フリックの途中でタッチが別のキーに移ったので、元のキーの続きとして扱う（\(Int(gap))pt 先）")
            } else if elapsed < 0.5, gap < 120 {
                // 引き継がなかったが、終わっていないフリックの近くで別のキーが押された。原因を調べるために残す（文字は書かない）
                KeyboardLog.add(
                    "終わっていないフリックの近くで別のキーが押された（\(Int(gap))pt 先、\(Int(elapsed * 1000))ms 後、元の指は \(Int(moved))pt 動いていた）"
                )
            }
        }
        active.insert(owner)
        last = Last(owner: owner, origin: result, location: location, time: Date())
        return result
    }

    /// 新しく始まったタッチを、終わっていないフリックの続きとみなすか。
    /// gap: 元の指が最後にいた位置から新しいタッチまでの距離、moved: 元の指が押した位置から動いた距離。
    /// 速いフリックでは、最後に位置が届いてから付け替えまでの間にも指が進むので、
    /// すでに動き出しているフリックは少し離れていても続きとみなす（別の指がここまで近くに来ることはまずない）
    static func continues(gap: CGFloat, moved: CGFloat) -> Bool {
        gap < 12 || (moved >= 8 && gap < 36)
    }

    func finish(owner: UUID) {
        active.remove(owner)
        adopted[owner] = nil
        if last?.owner == owner {
            last = nil
        }
    }
}

/// フリックで 5 方向の文字を入れるキー
struct FlickKey: View {
    /// [中央, 左, 上, 右, 下]
    let labels: [String]
    /// キーに出す文字（省略すると中央の文字）
    var title: String?
    /// 中央の文字の下に、フリックで入る文字を小さく並べて出す
    var showsFlickHints = false
    let flick: FlickModel
    let action: (String) -> Void

    /// これ以上指を動かしたらフリックとみなす距離
    static let threshold: CGFloat = 16

    @State private var id = UUID()

    var body: some View {
        GeometryReader { geometry in
            KeyFace(color: KeyColor.normal) {
                if showsFlickHints {
                    VStack(spacing: 0) {
                        Text(labels[0])
                            .font(.system(size: 22))
                        Text(labels.dropFirst().joined(separator: " "))
                            .font(.system(size: 10))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                } else {
                    Text(title ?? labels[0])
                        .font(.system(size: title == nil ? 22 : 17))
                }
            }
            .foregroundStyle(Color.primary)
            // 読み上げとテストから、キー 1 つとして見えるようにする
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title ?? labels[0])
            .accessibilityIdentifier("flick-\(labels[0])")
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(KeyboardView.coordinateSpace))
                    .onChanged { value in
                        let origin = origin(value, geometry)
                        let direction = Self.kanaDirection(from: origin.start, to: value.location, labels: origin.labels)
                        flick.update(FlickPreview(
                            frame: origin.frame,
                            direction: direction,
                            text: origin.labels[direction]
                        ))
                    }
                    .onEnded { value in
                        let origin = origin(value, geometry)
                        let direction = Self.kanaDirection(from: origin.start, to: value.location, labels: origin.labels)
                        flick.finish(owner: id)
                        flick.update(nil)
                        origin.action(origin.labels[direction])
                    }
            )
        }
    }

    private func origin(_ value: DragGesture.Value, _ geometry: GeometryProxy) -> FlickModel.Origin {
        flick.origin(owner: id, location: value.location, own: FlickModel.Origin(
            start: value.startLocation,
            labels: labels,
            frame: geometry.frame(in: .named(KeyboardView.coordinateSpace)),
            action: action
        ))
    }

    static func kanaDirection(from start: CGPoint, to location: CGPoint, labels: [String]) -> Int {
        let (dx, dy) = (location.x - start.x, location.y - start.y)
        guard max(abs(dx), abs(dy)) >= Self.threshold else { return 0 }
        let index: Int
        if abs(dx) > abs(dy) {
            index = dx < 0 ? 1 : 3
        } else {
            index = dy < 0 ? 2 : 4
        }
        // 割り当てのない方向は中央の文字にする
        return labels[index].isEmpty ? 0 : index
    }
}

/// 押しているフリックキーの上に重ねる表示。
/// 押すと青くなり、フリックするとその方向の隣のマスまで伸びる
struct FlickBubble: View {
    @ObservedObject var model: FlickModel
    @Environment(\.keyboardAccent) private var accent

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let preview = model.preview {
                let cell = targetCell(preview)
                let shape = preview.frame.union(cell)
                RoundedRectangle(cornerRadius: 6)
                    .fill(accent)
                    .shadow(color: .black.opacity(0.3), radius: 2, x: 0, y: 1)
                    .frame(width: shape.width, height: shape.height)
                    .position(x: shape.midX, y: shape.midY)
                Text(preview.text)
                    .font(.system(size: preview.text.count > 1 ? 20 : 28, weight: .medium))
                    .foregroundStyle(Color.white)
                    .position(x: cell.midX, y: cell.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 入る文字を出すマス（フリックした方向の隣。中央ならキー自身）
    private func targetCell(_ preview: FlickPreview) -> CGRect {
        let frame = preview.frame
        let stepX = frame.width + KeyboardView.spacing
        let stepY = frame.height + KeyboardView.spacing
        var cell: CGRect
        switch preview.direction {
        case 1: cell = frame.offsetBy(dx: -stepX, dy: 0)
        case 2: cell = frame.offsetBy(dx: 0, dy: -stepY)
        case 3: cell = frame.offsetBy(dx: stepX, dy: 0)
        case 4: cell = frame.offsetBy(dx: 0, dy: stepY)
        default: cell = frame
        }
        // 一番上の段を上にフリックしたとき、キーボードの外にはみ出さないようにする
        let top: CGFloat = 2
        if cell.minY < top {
            cell = CGRect(x: cell.minX, y: top, width: cell.width, height: cell.maxY - top)
        }
        return cell
    }
}

/// 文字キーと同じ見た目で、タップだけのキー
struct TapKey: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label).font(.system(size: 17))
        }
        .buttonStyle(KeyButtonStyle(color: KeyColor.normal, pressedColor: KeyColor.pressed))
    }
}

/// 機能キー（タブ切替・空白・改行など）
struct FunctionKey: View {
    enum Label {
        case text(String)
        case symbol(String)
    }

    let label: Label
    var isProminent = false
    let action: () -> Void
    @Environment(\.keyboardAccent) private var accent

    var body: some View {
        Button(action: action) {
            switch label {
            case .text(let text):
                Text(text).font(.system(size: 15))
            case .symbol(let name):
                Image(systemName: name).font(.system(size: 18))
            }
        }
        .buttonStyle(
            isProminent
                ? KeyButtonStyle(
                    color: accent, pressedColor: accent.opacity(0.6), textColor: Color.white
                )
                : KeyButtonStyle(color: KeyColor.function, pressedColor: KeyColor.functionPressed)
        )
    }
}

/// キーの形のボタン。押している間は色を変える
struct KeyButtonStyle: ButtonStyle {
    let color: Color
    let pressedColor: Color
    var textColor = Color.primary

    func makeBody(configuration: Configuration) -> some View {
        KeyFace(color: configuration.isPressed ? pressedColor : color) {
            configuration.label
        }
        .foregroundStyle(textColor)
    }
}

/// 削除キー。タップで 1 文字、押しっぱなしで連続、左フリックで行頭まで、上フリックで行末まで削除する
struct DeleteKey: View {
    let flick: FlickModel
    let onDelete: () -> Void
    let onDeleteToLineStart: () -> Void
    let onDeleteToLineEnd: () -> Void

    @State private var isPressed = false
    /// 行削除のフリックと判定する距離。押し始めに設定を読み直す
    @State private var threshold = CGFloat(KeyboardSettings.deleteFlickDistance)
    /// 押しっぱなしの連続削除が始まったか（始まっていたら、指を離したときには消さない）
    @State private var didRepeat = false
    @State private var timer: Timer?

    var body: some View {
        GeometryReader { geometry in
            KeyFace(color: KeyColor.function) {
                Image(systemName: "delete.left").font(.system(size: 18))
            }
            .foregroundStyle(Color.primary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("削除")
            .accessibilityIdentifier("delete")
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let direction = flickDirection(value.translation)
                        if !isPressed {
                            isPressed = true
                            didRepeat = false
                            threshold = CGFloat(KeyboardSettings.deleteFlickDistance)
                            startRepeat()
                        }
                        if direction != 0 {
                            stopRepeat()
                        }
                        flick.update(FlickPreview(
                            frame: geometry.frame(in: .named(KeyboardView.coordinateSpace)),
                            direction: direction,
                            text: direction == 1 ? "行頭" : direction == 2 ? "行末" : "⌫"
                        ))
                    }
                    .onEnded { value in
                        stopRepeat()
                        isPressed = false
                        flick.update(nil)
                        switch flickDirection(value.translation) {
                        case 1: onDeleteToLineStart()
                        case 2: onDeleteToLineEnd()
                        default:
                            if !didRepeat {
                                onDelete()
                            }
                        }
                    }
            )
        }
        .onDisappear(perform: stopRepeat)
    }

    /// 0: フリックなし, 1: 左, 2: 上
    private func flickDirection(_ translation: CGSize) -> Int {
        let (dx, dy) = (translation.width, translation.height)
        // 行削除は取り消せないので、文字キーより長く動かさないと反応しないようにする（距離はアプリで設定）
        guard max(abs(dx), abs(dy)) >= threshold else { return 0 }
        if abs(dx) > abs(dy) {
            return dx < 0 ? 1 : 0
        }
        return dy < 0 ? 2 : 0
    }

    /// 少し待ってから連続で削除する
    private func startRepeat() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
            didRepeat = true
            onDelete()
            timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                onDelete()
            }
        }
    }

    private func stopRepeat() {
        timer?.invalidate()
        timer = nil
    }
}

// MARK: - 色

private struct KeyboardAccentKey: EnvironmentKey {
    static let defaultValue = Color(hex: KeyboardSettings.defaultAccentColor)
}

extension EnvironmentValues {
    /// フリックの表示・候補の選択・確定キーの色
    var keyboardAccent: Color {
        get { self[KeyboardAccentKey.self] }
        set { self[KeyboardAccentKey.self] = newValue }
    }
}
