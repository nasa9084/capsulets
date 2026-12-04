import SwiftUI

/// QWERTY layout keys. Switch between English and numbers/symbols (Japanese input is done with the flick layout)
struct QwertyKeys: View {
    @ObservedObject var state: KeyboardState
    /// Width of the area where keys are laid out
    let width: CGFloat

    private var spacing: CGFloat { KeyboardView.spacing }
    /// Width of one character key (10 per row)
    private var unit: CGFloat { (width - spacing * 9) / 10 }
    /// Width of the function keys in the bottom row (switch, globe, return)
    private var bottomSideWidth: CGFloat { unit * 1.25 }

    private static let letters = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l", "."],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private static let symbols = [
        [
            ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
            ["-", "/", ":", ";", "(", ")", "¥", "&", "@", "\""],
            [".", ",", "?", "!", "'", "`"],
        ],
        [
            ["[", "]", "{", "}", "#", "%", "^", "*", "+", "="],
            ["_", "\\", "|", "~", "<", ">", "$", "€", "£", "…"],
            [".", ",", "?", "!", "'", "§", "†"],
        ],
    ]

    /// Flick of the "." key. [center, left, up, right, down]
    private static let periodFlicks = [".", ",", ":", "", ";"]

    private var rows: [[String]] {
        state.tab == .number ? Self.symbols[state.symbolPage] : Self.letters
    }

    var body: some View {
        VStack(spacing: spacing) {
            letterRow(rows[0])
            letterRow(rows[1])
            HStack(spacing: spacing) {
                modeKey
                letterRow(rows[2])
                if state.tab == .number, state.symbolPage == 0 {
                    PressKey(
                        color: KeyColor.normal, pressedColor: KeyColor.pressed,
                        identifier: "emoji-open", accessibilityLabel: "絵文字",
                        action: { state.openEmoji() }
                    ) {
                        Image(systemName: "face.smiling").font(.system(size: 20))
                    }
                    .frame(width: unit)
                }
                DeleteKey(
                    flick: state.flick,
                    onDelete: { state.delete() },
                    onDeleteToLineStart: { state.deleteToLineStart() },
                    onDeleteToLineEnd: { state.deleteToLineEnd() }
                )
            }
            HStack(spacing: spacing) {
                FunctionKey(label: .text(state.tab == .number ? "ABC" : "123")) { state.switchTab() }
                    .frame(width: bottomSideWidth)
                GlobeKey(
                    menu: state.snippetMenu,
                    keyboardWidth: width + KeyboardView.padding * 2,
                    menuMinX: KeyboardView.padding + (bottomSideWidth + spacing) * 2,
                    onTap: { state.toggleLayout() },
                    onMenuOpen: { state.playSound(.function) },
                    onSelect: { state.insertSnippet($0) }
                )
                .frame(width: bottomSideWidth)
                FunctionKey(label: .symbol("keyboard.chevron.compact.down"), id: "dismiss") { state.dismissKeyboard() }
                    .frame(width: unit)
                PressKey(
                    color: KeyColor.normal, pressedColor: KeyColor.pressed,
                    identifier: nil, accessibilityLabel: "space",
                    action: { state.space() }
                ) {
                    Text("space").font(.system(size: 16))
                }
                // Close up the gap between the two arrows so they look like one unit
                HStack(spacing: 1) {
                    FunctionKey(label: .symbol("arrow.left"), id: "cursor-left") { state.moveCursor(-1) }
                    FunctionKey(label: .symbol("arrow.right"), id: "cursor-right") { state.moveCursor(1) }
                }
                .frame(width: unit * 1.9)
                FunctionKey(label: .symbol("return"), id: "return") { state.enter() }
                    .frame(width: bottomSideWidth)
            }
        }
    }

    private func letterRow(_ keys: [String]) -> some View {
        HStack(spacing: spacing) {
            ForEach(keys, id: \.self) { key in
                if key == ".", state.tab != .number {
                    // Only the "." on the letter page can type commonly used symbols by flicking.
                    // It is the rightmost key, so right-flick is not used (the extended display would go off screen)
                    FlickKey(labels: Self.periodFlicks, flick: state.flick) {
                        state.inputQwerty($0)
                    }
                    .frame(width: unit)
                } else {
                    let label = state.shift == .off ? key : key.uppercased()
                    LetterKey(label: label, flick: state.flick) { state.inputQwerty(key) }
                        .frame(width: unit)
                }
            }
        }
    }

    /// Left end of the third row. Shift for letters, page switch of symbols for numbers/symbols
    @ViewBuilder private var modeKey: some View {
        if state.tab == .number {
            FunctionKey(label: .text(state.symbolPage == 0 ? "#+=" : "123")) { state.toggleSymbolPage() }
        } else {
            FunctionKey(label: .symbol(shiftSymbol), id: "shift") { state.toggleShift() }
        }
    }

    private var shiftSymbol: String {
        switch state.shift {
        case .off: "shift"
        case .once: "shift.fill"
        case .locked: "capslock.fill"
        }
    }
}

/// A key that enters one character on tap. While pressed, it extends upward to show the character large
struct LetterKey: View {
    let label: String
    let flick: FlickModel
    let action: () -> Void

    var body: some View {
        GeometryReader { geometry in
            KeyFace(color: KeyColor.normal) {
                Text(label).font(.system(size: 22))
            }
            .foregroundStyle(Color.primary)
            .accessibilityHidden(true)
            // Touches are received with UIKit (KeyTouch.swift). To accessibility and tests, this looks like a single key
            .overlay {
                KeyTouchSurface(
                    identifier: "key-\(label)",
                    label: label,
                    kind: "文字キー",
                    began: { _ in
                        flick.update(FlickPreview(
                            frame: geometry.frame(in: .named(KeyboardView.coordinateSpace)),
                            direction: 2,
                            text: label
                        ))
                    },
                    ended: { _, _ in
                        flick.update(nil)
                        action()
                    },
                    cancelled: { flick.update(nil) },
                    activate: action
                )
            }
        }
    }
}
