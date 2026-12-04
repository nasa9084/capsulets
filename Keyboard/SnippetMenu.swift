import SwiftUI

/// State of the snippet list shown by long-pressing the globe key
final class SnippetMenuModel: ObservableObject {
    @Published var isVisible = false
    @Published var snippets: [Snippet] = []
    /// The row the finger is on
    @Published var hovered: Int?
    var keyboardWidth: CGFloat = 0
    /// Left edge of the list (just right of the globe key)
    var minX: CGFloat = 0

    func show(keyboardWidth: CGFloat, minX: CGFloat) {
        self.keyboardWidth = keyboardWidth
        self.minX = minX
        // Reload each time it opens so edits in the app are reflected immediately
        snippets = Array(SnippetStore.load().prefix(SnippetMenuLayout.maxRows))
        hovered = nil
        isVisible = true
    }

    func hide() {
        isVisible = false
        hovered = nil
    }

    func hover(at point: CGPoint) {
        let index = SnippetMenuLayout.index(at: point, keyboardWidth: keyboardWidth, minX: minX, rows: snippets.count)
        if hovered != index {
            hovered = index
        }
    }
}

/// Position of the list. Placed to the right of the globe key, aligned at the bottom
enum SnippetMenuLayout {
    static let rowHeight: CGFloat = 38
    static let maxRows = Int((KeyboardView.totalHeight - KeyboardView.padding * 2) / rowHeight)

    static func frame(keyboardWidth: CGFloat, minX: CGFloat, rows: Int) -> CGRect {
        let padding = KeyboardView.padding
        let height = CGFloat(max(rows, 1)) * rowHeight
        return CGRect(
            x: minX,
            y: KeyboardView.totalHeight - padding - height,
            width: keyboardWidth - padding - minX,
            height: height
        )
    }

    /// The row at the finger's position. nil if the finger has not reached the list
    static func index(at point: CGPoint, keyboardWidth: CGFloat, minX: CGFloat, rows: Int) -> Int? {
        guard rows > 0 else { return nil }
        let frame = frame(keyboardWidth: keyboardWidth, minX: minX, rows: rows)
        guard point.x >= frame.minX else { return nil }
        // Even if the finger goes above the list, keep the top row selected
        let row = Int(((point.y - frame.minY) / rowHeight).rounded(.down))
        return min(max(row, 0), rows - 1)
    }
}

/// The app this keyboard is contained in. Used to show that app's name even in a split-out app (the keyboard-only app)
enum ContainingApp {
    /// The name shown on the home screen. Capsulets when outside the extension (such as the test app) or when it could not be read
    static let name: String = {
        let url = Bundle.main.bundleURL
        // An extension lives in <app>.app/PlugIns/<extension>.appex
        guard url.pathExtension == "appex",
              let app = Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent()),
              let name = (app.localizedInfoDictionary?["CFBundleDisplayName"]
                  ?? app.infoDictionary?["CFBundleDisplayName"]) as? String,
              !name.isEmpty
        else { return "Capsulets" }
        return name
    }()
}

/// The snippet list. The row the finger is on turns blue, and lifting enters it
struct SnippetMenu: View {
    @ObservedObject var model: SnippetMenuModel
    @Environment(\.keyboardAccent) private var accent

    var body: some View {
        ZStack(alignment: .topLeading) {
            if model.isVisible {
                let frame = SnippetMenuLayout.frame(
                    keyboardWidth: model.keyboardWidth, minX: model.minX, rows: model.snippets.count
                )
                VStack(spacing: 0) {
                    if model.snippets.isEmpty {
                        row(Text("定型文は \(ContainingApp.name) アプリで登録").foregroundStyle(Color.secondary), isHovered: false)
                    } else {
                        ForEach(Array(model.snippets.enumerated()), id: \.element.id) { index, snippet in
                            row(
                                Text(snippet.text.replacingOccurrences(of: "\n", with: "⏎")),
                                isHovered: model.hovered == index
                            )
                        }
                    }
                }
                .background(Color(uiColor: .systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.35), radius: 6, x: 0, y: 2)
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ text: Text, isHovered: Bool) -> some View {
        text
            .font(.system(size: 16))
            .lineLimit(1)
            .truncationMode(.tail)
            .foregroundStyle(isHovered ? Color.white : Color.primary)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: SnippetMenuLayout.rowHeight)
            .background(isHovered ? accent : Color.clear)
    }
}

/// The globe key. Tap switches between flick and QWERTY, long press shows the snippet list
struct GlobeKey: View {
    let menu: SnippetMenuModel
    let keyboardWidth: CGFloat
    let menuMinX: CGFloat
    let onTap: () -> Void
    let onMenuOpen: () -> Void
    let onSelect: (Snippet) -> Void

    @State private var isPressed = false

    /// Long-press wait time. Held by reference so it does not trigger a redraw
    private final class Touch {
        var timer: Timer?

        func stop() {
            timer?.invalidate()
            timer = nil
        }
    }

    @State private var touch = Touch()

    var body: some View {
        GeometryReader { geometry in
            KeyFace(color: isPressed ? KeyColor.functionPressed : KeyColor.function) {
                Image(systemName: "globe").font(.system(size: 18))
            }
            .foregroundStyle(Color.primary)
            .accessibilityHidden(true)
            // Touches are received with UIKit (KeyTouch.swift). Even if the finger slides over the list, this key keeps the touch
            .overlay {
                KeyTouchSurface(
                    identifier: "globe",
                    label: "次のキーボード",
                    traits: .button,
                    kind: "地球儀キー",
                    began: { _ in
                        isPressed = true
                        touch.stop()
                        touch.timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { _ in
                            menu.show(keyboardWidth: keyboardWidth, minX: menuMinX)
                            onMenuOpen()
                        }
                    },
                    moved: { point, _ in
                        if menu.isVisible {
                            menu.hover(at: keyboardPoint(point, geometry))
                        }
                    },
                    ended: { _, _ in
                        touch.stop()
                        isPressed = false
                        if menu.isVisible {
                            let selected = menu.hovered.flatMap { menu.snippets.indices.contains($0) ? menu.snippets[$0] : nil }
                            menu.hide()
                            if let selected {
                                onSelect(selected)
                            }
                        } else {
                            onTap()
                        }
                    },
                    cancelled: {
                        touch.stop()
                        isPressed = false
                        menu.hide()
                    },
                    activate: onTap
                )
            }
        }
        .onDisappear {
            touch.stop()
            menu.hide()
        }
    }

    /// Convert a position inside the key to a position in the whole keyboard (the snippet list is laid out in whole-keyboard coordinates)
    private func keyboardPoint(_ point: CGPoint, _ geometry: GeometryProxy) -> CGPoint {
        let frame = geometry.frame(in: .named(KeyboardView.coordinateSpace))
        return CGPoint(x: frame.minX + point.x, y: frame.minY + point.y)
    }
}
