import SwiftUI
import UIKit

/// The whole keyboard. Conversion candidates on top, and below them the keys in 5 columns × 4 rows
struct KeyboardView: View {
    @ObservedObject var state: KeyboardState

    static let coordinateSpace = "keyboard"

    static let candidateBarHeight: CGFloat = 34
    static let keyHeight: CGFloat = 50
    static let spacing: CGFloat = 6
    static let padding: CGFloat = 4
    static let totalHeight: CGFloat = candidateBarHeight + keyHeight * 4 + spacing * 3 + padding * 2
    /// On screens wider than this (such as the inner screen of the iPhone Duo), narrow the keyboard and move it to the left, right, or center
    static let wideThreshold: CGFloat = 600
    /// Keyboard width on wide screens (about the same as a larger iPhone)
    static let wideWidth: CGFloat = 440

    var body: some View {
        GeometryReader { geometry in
            let isWide = geometry.size.width > Self.wideThreshold
            content(isWide: isWide)
                .frame(width: isWide ? Self.wideWidth : geometry.size.width)
                .frame(maxWidth: .infinity, alignment: state.wideAlignment.alignment)
        }
        .frame(height: Self.totalHeight)
        // Even when iOS makes the keyboard taller than specified, align it to the top without leaving a gap above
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

    /// Conversion candidates and keys
    ///
    /// Note: in the real keyboard extension, touching the band about 17pt from the top of the keyboard does not start SwiftUI gestures (including Button)
    /// (the touch arrives, but SwiftUI does not receive it). Pressable things placed in this band (the candidate strip, the candidate list header, and so on)
    /// must receive touches with UIKit (CandidateStrip, TouchTarget). Confirmed by the extension-e2e tests. See docs/keyboard-notes.md
    private func keys(isWide: Bool) -> some View {
        VStack(spacing: 0) {
            CandidateBar(state: state)
                .frame(height: Self.candidateBarHeight)
                // Blend into the keyboard panel iOS draws, and draw a line at the boundary with the keys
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

    // MARK: - Left column (tab switch, cursor, keyboard switch and snippets)

    private func leftColumn(keyboardWidth: CGFloat, unit: CGFloat) -> some View {
        VStack(spacing: Self.spacing) {
            FunctionKey(label: .symbol("keyboard.chevron.compact.down"), id: "dismiss") { state.dismissKeyboard() }
            FunctionKey(label: .symbol("arrow.left"), id: "cursor-left") { state.moveCursor(-1) }
            // Show the name of the tab it switches to when pressed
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

    // MARK: - Center 3 columns (flick keys)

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
                    // While shifted, uppercase the key's characters too (the display while pressed is also uppercase)
                    let keys = KanaTable.englishRows[row].map { labels in
                        state.shift == .off ? labels : labels.map { $0.uppercased() }
                    }
                    keyRow(keys, showsAllLabels: true) { state.inputFlickEnglish($0) }
                }
                HStack(spacing: Self.spacing) {
                    PressKey(
                        color: KeyColor.normal, pressedColor: KeyColor.pressed,
                        identifier: "shift", accessibilityLabel: "シフト",
                        action: { state.toggleShift() }
                    ) {
                        Image(systemName: shiftSymbol).font(.system(size: 20))
                    }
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

    /// showsAllLabels: lay out the characters for every direction on the key (for example the letter key "abc")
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

    // MARK: - Right column (delete, cursor, space, return)

    private var rightColumn: some View {
        VStack(spacing: Self.spacing) {
            DeleteKey(
                flick: state.flick,
                onDelete: { state.delete() },
                onDeleteToLineStart: { state.deleteToLineStart() },
                onDeleteToLineEnd: { state.deleteToLineEnd() }
            )
            FunctionKey(label: .symbol("arrow.right"), id: "cursor-right") { state.moveCursor(1) }
            FunctionKey(label: .text(state.isComposing ? "変換" : "空白")) { state.space() }
            FunctionKey(label: .text(state.isComposing ? "確定" : "改行"), isProminent: state.isComposing) {
                state.enter()
            }
        }
    }
}

// MARK: - Conversion candidates

/// The candidate strip. Its content and touch handling are in UIKit (CandidateStrip.swift)
struct CandidateBar: View {
    @ObservedObject var state: KeyboardState
    @Environment(\.keyboardAccent) private var accent

    var body: some View {
        // When there are no candidates or completions, show a button to enter the clipboard's text
        let showsClipboard = state.barItems.isEmpty && !state.isComposing && state.canInsertClipboard
        CandidateStrip(
            items: showsClipboard ? [] : state.barItems,
            showsClipboard: showsClipboard,
            accent: accent,
            onSelect: { state.tapBarItem($0) },
            onClipboard: { state.insertClipboard() }
        )
    }
}

/// Touch decisions for the candidate strip (the screen-independent part; kept outside the View so it can be unit tested)
enum CandidateTouch {
    /// Which index in the list at release corresponds to the candidate at oldIndex in the list when the finger landed.
    /// If the list is unchanged, the same index. If it changed, the same position if it holds the same text, otherwise the first candidate with the same text.
    /// nil when it cannot be found (it disappeared from the list before release) and when oldIndex is outside the list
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

// MARK: - Keys

enum KeyColor {
    static let normal = dynamic(light: UIColor(white: 1, alpha: 1), dark: UIColor(white: 0.42, alpha: 1))
    static let function = dynamic(
        light: UIColor(red: 0.67, green: 0.70, blue: 0.75, alpha: 1), dark: UIColor(white: 0.27, alpha: 1)
    )
    /// The character key being pressed
    static let pressed = dynamic(
        light: UIColor(red: 0.62, green: 0.66, blue: 0.72, alpha: 1), dark: UIColor(white: 0.72, alpha: 1)
    )
    /// The function key being pressed (it brightens, as in standard iOS)
    static let functionPressed = dynamic(light: UIColor(white: 1, alpha: 1), dark: UIColor(white: 0.45, alpha: 1))

    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
}

/// The key's appearance (a rounded-corner plate and the shadow below)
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

/// State of the flick key while being pressed
struct FlickPreview: Equatable {
    /// The key's position (in whole-keyboard coordinates)
    var frame: CGRect
    /// 0: center, 1: left, 2: up, 3: right, 4: down
    var direction: Int
    /// The character entered when the finger lifts
    var text: String
}

/// Conveys the state of the key being pressed to the overlay display (FlickBubble).
/// Kept separate from KeyboardState so the whole keyboard does not have to be redrawn
final class FlickModel: ObservableObject {
    @Published var preview: FlickPreview?

    func update(_ next: FlickPreview?) {
        if preview != next {
            preview = next
        }
    }

    /// Release everything held (when the keyboard terminates)
    func reset() {
        preview = nil
    }
}

/// A key that enters characters in 5 directions by flicking
struct FlickKey: View {
    /// [center, left, up, right, down]
    let labels: [String]
    /// The character shown on the key (the center character if omitted)
    var title: String?
    /// Lay out small the characters entered by flicking, below the center character
    var showsFlickHints = false
    let flick: FlickModel
    let action: (String) -> Void

    /// The distance beyond which moving the finger counts as a flick
    static let threshold: CGFloat = 16

    /// The position where the press began. Held by reference so it does not trigger a redraw
    private final class Touch {
        var start: CGPoint?
    }

    @State private var touch = Touch()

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
            .accessibilityHidden(true)
            // Touches are received with UIKit (KeyTouch.swift). To accessibility and tests, this looks like a single key
            .overlay {
                KeyTouchSurface(
                    identifier: "flick-\(labels[0])",
                    label: title ?? labels[0],
                    kind: "フリックキー",
                    began: { point in
                        touch.start = point
                        show(point, geometry)
                    },
                    moved: { point, _ in show(point, geometry) },
                    ended: { point, _ in
                        let direction = Self.kanaDirection(from: touch.start ?? point, to: point, labels: labels)
                        touch.start = nil
                        flick.update(nil)
                        action(labels[direction])
                    },
                    cancelled: {
                        touch.start = nil
                        flick.update(nil)
                    },
                    commitsCancelledFlick: true,
                    activate: { action(labels[0]) }
                )
            }
        }
    }

    private func show(_ point: CGPoint, _ geometry: GeometryProxy) {
        let direction = Self.kanaDirection(from: touch.start ?? point, to: point, labels: labels)
        flick.update(FlickPreview(
            frame: geometry.frame(in: .named(KeyboardView.coordinateSpace)),
            direction: direction,
            text: labels[direction]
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
        // Use the center character for directions with no assignment
        return labels[index].isEmpty ? 0 : index
    }
}

/// The display overlaid on the flick key being pressed.
/// It turns blue when pressed, and when flicked it extends to the adjacent cell in that direction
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

    /// The cell that shows the character to be entered (adjacent in the flicked direction; the key itself if center)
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
        // When flicking the top row upward, keep it from sticking out of the keyboard
        let top: CGFloat = 2
        if cell.minY < top {
            cell = CGRect(x: cell.minX, y: top, width: cell.width, height: cell.maxY - top)
        }
        return cell
    }
}

/// A tap-only key that looks the same as a character key
struct TapKey: View {
    let label: String
    let action: () -> Void

    var body: some View {
        PressKey(
            color: KeyColor.normal, pressedColor: KeyColor.pressed,
            identifier: nil, accessibilityLabel: label, kind: "文字キー", action: action
        ) {
            Text(label).font(.system(size: 17))
        }
    }
}

/// Function keys (tab switch, space, return, and so on)
struct FunctionKey: View {
    enum Label {
        case text(String)
        case symbol(String)
    }

    let label: Label
    var isProminent = false
    /// The name for tests to find it by (can be omitted for character keys, which can be found by their character)
    var id: String?
    let action: () -> Void
    @Environment(\.keyboardAccent) private var accent

    var body: some View {
        PressKey(
            color: isProminent ? accent : KeyColor.function,
            pressedColor: isProminent ? accent.opacity(0.6) : KeyColor.functionPressed,
            textColor: isProminent ? Color.white : Color.primary,
            identifier: id,
            accessibilityLabel: accessibilityText,
            action: action
        ) {
            switch label {
            case .text(let text):
                Text(text).font(.system(size: 15))
            case .symbol(let name):
                Image(systemName: name).font(.system(size: 18))
            }
        }
    }

    /// The name read aloud
    private var accessibilityText: String {
        switch label {
        case .text(let text):
            return text
        case .symbol(let name):
            return Self.symbolNames[name] ?? name
        }
    }

    private static let symbolNames: [String: String] = [
        "keyboard.chevron.compact.down": "キーボードを閉じる",
        "arrow.left": "左へ",
        "arrow.right": "右へ",
        "arrow.left.to.line": "範囲を縮める",
        "arrow.right.to.line": "範囲を伸ばす",
        "return": "改行",
        "shift": "シフト",
        "shift.fill": "シフト",
        "capslock.fill": "大文字のまま",
        "face.smiling": "絵文字",
    ]
}

/// A key-shaped button. It changes color while pressed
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

/// The delete key. Tap deletes one character, hold deletes continuously, flick left deletes to the start of the line, flick up deletes to the end of the line
struct DeleteKey: View {
    let flick: FlickModel
    let onDelete: () -> Void
    let onDeleteToLineStart: () -> Void
    let onDeleteToLineEnd: () -> Void

    /// State while pressed. Held by reference so it does not trigger a redraw
    private final class Touch {
        var start: CGPoint?
        /// The distance that counts as a line-delete flick. Reloaded from settings at the start of a press
        var threshold = CGFloat(KeyboardSettings.deleteFlickDistance)
        /// Whether continuous deletion by holding has started (if so, do not delete again when the finger lifts)
        var didRepeat = false
        var timer: Timer?

        func stopRepeat() {
            timer?.invalidate()
            timer = nil
        }
    }

    @State private var touch = Touch()

    var body: some View {
        GeometryReader { geometry in
            KeyFace(color: KeyColor.function) {
                Image(systemName: "delete.left").font(.system(size: 18))
            }
            .foregroundStyle(Color.primary)
            .accessibilityHidden(true)
            .overlay {
                KeyTouchSurface(
                    identifier: "delete",
                    label: "削除",
                    traits: .button,
                    kind: "削除キー",
                    began: { point in
                        touch.start = point
                        touch.didRepeat = false
                        touch.threshold = CGFloat(KeyboardSettings.deleteFlickDistance)
                        startRepeat()
                        show(direction: 0, geometry)
                    },
                    moved: { point, _ in
                        let direction = flickDirection(from: touch.start ?? point, to: point)
                        if direction != 0 {
                            touch.stopRepeat()
                        }
                        show(direction: direction, geometry)
                    },
                    ended: { point, _ in
                        touch.stopRepeat()
                        flick.update(nil)
                        let direction = flickDirection(from: touch.start ?? point, to: point)
                        touch.start = nil
                        switch direction {
                        case 1: onDeleteToLineStart()
                        case 2: onDeleteToLineEnd()
                        default:
                            if !touch.didRepeat {
                                onDelete()
                            }
                        }
                    },
                    cancelled: {
                        touch.stopRepeat()
                        touch.start = nil
                        flick.update(nil)
                    },
                    activate: onDelete
                )
            }
        }
        .onDisappear { touch.stopRepeat() }
    }

    private func show(direction: Int, _ geometry: GeometryProxy) {
        flick.update(FlickPreview(
            frame: geometry.frame(in: .named(KeyboardView.coordinateSpace)),
            direction: direction,
            text: direction == 1 ? "行頭" : direction == 2 ? "行末" : "⌫"
        ))
    }

    /// 0: no flick, 1: left, 2: up
    private func flickDirection(from start: CGPoint, to location: CGPoint) -> Int {
        let (dx, dy) = (location.x - start.x, location.y - start.y)
        // Line deletion cannot be undone, so require moving longer than for character keys (the distance is set in the app)
        guard max(abs(dx), abs(dy)) >= touch.threshold else { return 0 }
        if abs(dx) > abs(dy) {
            return dx < 0 ? 1 : 0
        }
        return dy < 0 ? 2 : 0
    }

    /// Wait a bit, then delete continuously
    private func startRepeat() {
        touch.stopRepeat()
        let touch = touch
        touch.timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
            touch.didRepeat = true
            onDelete()
            touch.timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
                onDelete()
            }
        }
    }
}

// MARK: - Colors

private struct KeyboardAccentKey: EnvironmentKey {
    static let defaultValue = Color(hex: KeyboardSettings.defaultAccentColor)
}

extension EnvironmentValues {
    /// Colors for flick display, candidate selection, and the confirm key
    var keyboardAccent: Color {
        get { self[KeyboardAccentKey.self] }
        set { self[KeyboardAccentKey.self] = newValue }
    }
}
