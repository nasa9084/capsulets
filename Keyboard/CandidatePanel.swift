import SwiftUI

/// A list of conversion candidates spread over the whole keyboard. Opened with the "convert" key while typing.
/// The text being typed is at the top (with the range to convert highlighted), the candidates are in the middle, and range adjustment, next candidate and commit are at the bottom
struct CandidatePanel: View {
    @ObservedObject var state: KeyboardState
    /// True while a finger is touching the close button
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

    /// The text being typed. Shows the range to convert in color
    private var header: some View {
        HStack(spacing: 0) {
            let rest = String(state.composingText.dropFirst(state.targetText.count))
            (Text(state.targetText).foregroundStyle(Color.white) + Text(rest).foregroundStyle(Color.primary))
                .font(.system(size: 18))
                .lineLimit(1)
                .background(alignment: .leading) {
                    // Only the range part gets a background
                    Text(state.targetText)
                        .font(.system(size: 18))
                        .foregroundStyle(.clear)
                        .background(state.accent)
                }
                .padding(.horizontal, 10)
            Spacer()
            // This header sits in the strip at the top of the keyboard, and in an extension SwiftUI's Button does not respond in the upper half.
            // Touches are received with UIKit (TouchTarget) (docs/keyboard-notes.md)
            Image(systemName: "xmark")
                .font(.system(size: 16))
                .foregroundStyle(Color.primary)
                // Dim it while pressed, like the old Button (.plain)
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

    /// Width of the keys that shrink / extend the range
    static let rangeKeyWidth: CGFloat = 56

    private var bottomBar: some View {
        HStack(spacing: 1) {
            // Fix the width of ⇤ ⇥ (otherwise the "next candidate" and "commit" keys, which expand horizontally, squeeze them thin and they are hard to press)
            FunctionKey(label: .symbol("arrow.left.to.line"), id: "range-shrink") { state.moveCursor(-1) }
                .frame(width: Self.rangeKeyWidth)
            FunctionKey(label: .symbol("arrow.right.to.line"), id: "range-extend") { state.moveCursor(1) }
                .frame(width: Self.rangeKeyWidth)
            FunctionKey(label: .text("次候補")) { state.nextCandidate() }
                .frame(maxWidth: .infinity)
            FunctionKey(label: .text("確定"), isProminent: true) { state.enter() }
                .frame(maxWidth: .infinity)
        }
    }
}
