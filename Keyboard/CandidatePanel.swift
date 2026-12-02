import SwiftUI

/// 変換候補をキーボード全体に広げた一覧。入力中に「変換」キーで開く。
/// 上に入力中の文字（変換する範囲を強調）、真ん中に候補、下に範囲の調整・次候補・確定
struct CandidatePanel: View {
    @ObservedObject var state: KeyboardState
    /// 閉じるボタンに指が触れている間 true
    @State private var isClosePressed = false

    private static let bottomBarHeight: CGFloat = 50
    private let columns = [GridItem(.flexible(), spacing: 1), GridItem(.flexible(), spacing: 1)]

    var body: some View {
        VStack(spacing: 0) {
            header
                .frame(height: KeyboardView.candidateBarHeight)
            ScrollViewReader { reader in
                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, spacing: 1) {
                        ForEach(Array(state.candidates.enumerated()), id: \.offset) { index, candidate in
                            Button {
                                state.tapCandidate(index)
                            } label: {
                                Text(candidate.text)
                                    .font(.system(size: 20))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                                    .foregroundStyle(state.selectedCandidate == index ? Color.white : Color.primary)
                                    .padding(.horizontal, 10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .frame(height: 46)
                                    .background(state.selectedCandidate == index ? state.accent : KeyColor.normal)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("panel-candidate-\(index)")
                            .id(index)
                        }
                    }
                }
                .background(KeyColor.function.opacity(0.4))
                .onChange(of: state.selectedCandidate) { _, index in
                    if let index {
                        reader.scrollTo(index, anchor: .center)
                    }
                }
            }
            bottomBar
                .frame(height: Self.bottomBarHeight)
        }
    }

    /// 入力中の文字。変換する範囲を色付きで見せる
    private var header: some View {
        HStack(spacing: 0) {
            let rest = String(state.composingText.dropFirst(state.targetText.count))
            (Text(state.targetText).foregroundStyle(Color.white) + Text(rest).foregroundStyle(Color.primary))
                .font(.system(size: 18))
                .lineLimit(1)
                .background(alignment: .leading) {
                    // 範囲の部分だけ背景を付ける
                    Text(state.targetText)
                        .font(.system(size: 18))
                        .foregroundStyle(.clear)
                        .background(state.accent)
                }
                .padding(.horizontal, 10)
            Spacer()
            // この見出しはキーボードの上端の帯にあり、拡張機能では SwiftUI の Button が上半分で反応しない。
            // タッチは UIKit（TouchTarget）で受ける（docs/keyboard-notes.md）
            Image(systemName: "xmark")
                .font(.system(size: 16))
                .foregroundStyle(Color.primary)
                // 押している間は、以前の Button（.plain）と同じように薄くする
                .opacity(isClosePressed ? 0.3 : 1)
                .frame(width: 44, height: KeyboardView.candidateBarHeight)
                .accessibilityHidden(true)
                .overlay {
                    TouchTarget(identifier: "panel-close", label: "閉じる", isPressed: $isClosePressed) {
                        state.closeCandidatePanel()
                    }
                }
        }
        .background(Color(uiColor: .systemBackground))
    }

    /// 範囲を縮める・伸ばすキーの幅
    static let rangeKeyWidth: CGFloat = 56

    private var bottomBar: some View {
        HStack(spacing: 1) {
            // ⇤ ⇥ は幅を決めておく（決めないと、横に広がる「次候補」「確定」に押されて細くなり、押しにくい）
            FunctionKey(label: .symbol("arrow.left.to.line")) { state.moveCursor(-1) }
                .frame(width: Self.rangeKeyWidth)
                .accessibilityIdentifier("range-shrink")
            FunctionKey(label: .symbol("arrow.right.to.line")) { state.moveCursor(1) }
                .frame(width: Self.rangeKeyWidth)
                .accessibilityIdentifier("range-extend")
            FunctionKey(label: .text("次候補")) { state.nextCandidate() }
                .frame(maxWidth: .infinity)
            FunctionKey(label: .text("確定"), isProminent: true) { state.enter() }
                .frame(maxWidth: .infinity)
        }
    }
}
