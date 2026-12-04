import SwiftUI

/// 地球儀キーの長押しで出す定型文リストの状態
final class SnippetMenuModel: ObservableObject {
    @Published var isVisible = false
    @Published var snippets: [Snippet] = []
    /// 指が乗っている行
    @Published var hovered: Int?
    var keyboardWidth: CGFloat = 0
    /// リストの左端（地球儀キーのすぐ右）
    var minX: CGFloat = 0

    func show(keyboardWidth: CGFloat, minX: CGFloat) {
        self.keyboardWidth = keyboardWidth
        self.minX = minX
        // 開くたびに読み直して、アプリでの編集をすぐ反映する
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

/// リストの位置。地球儀キーの右側に、下ぞろえで並べる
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

    /// 指の位置にある行。リストまで指が来ていなければ nil
    static func index(at point: CGPoint, keyboardWidth: CGFloat, minX: CGFloat, rows: Int) -> Int? {
        guard rows > 0 else { return nil }
        let frame = frame(keyboardWidth: keyboardWidth, minX: minX, rows: rows)
        guard point.x >= frame.minX else { return nil }
        // リストより上まで指が行っても、一番上の行を選んだままにする
        let row = Int(((point.y - frame.minY) / rowHeight).rounded(.down))
        return min(max(row, 0), rows - 1)
    }
}

/// このキーボードが入っているアプリ。分けたアプリ（キーボードだけのアプリ）でも、そのアプリの名前を出すために使う
enum ContainingApp {
    /// ホーム画面に出る名前。拡張機能の外（テスト用のアプリなど）や、読めなかったときは Capsulets
    static let name: String = {
        let url = Bundle.main.bundleURL
        // 拡張機能は <アプリ>.app/PlugIns/<拡張機能>.appex に入っている
        guard url.pathExtension == "appex",
              let app = Bundle(url: url.deletingLastPathComponent().deletingLastPathComponent()),
              let name = (app.localizedInfoDictionary?["CFBundleDisplayName"]
                  ?? app.infoDictionary?["CFBundleDisplayName"]) as? String,
              !name.isEmpty
        else { return "Capsulets" }
        return name
    }()
}

/// 定型文リスト。指を乗せた行が青くなり、離すと入力される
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

/// 地球儀キー。タップでフリックと QWERTY の切り替え、長押しで定型文リスト
struct GlobeKey: View {
    let menu: SnippetMenuModel
    let keyboardWidth: CGFloat
    let menuMinX: CGFloat
    let onTap: () -> Void
    let onMenuOpen: () -> Void
    let onSelect: (Snippet) -> Void

    @State private var isPressed = false

    /// 長押しの待ち時間。描き直しを起こさないよう、参照で持つ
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
            // タッチは UIKit で受ける（KeyTouch.swift）。リストの上で指をすべらせても、このキーがタッチを持ち続ける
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

    /// キーの中の位置を、キーボード全体の位置にする（定型文リストはキーボード全体の座標で並べている）
    private func keyboardPoint(_ point: CGPoint, _ geometry: GeometryProxy) -> CGPoint {
        let frame = geometry.frame(in: .named(KeyboardView.coordinateSpace))
        return CGPoint(x: frame.minX + point.x, y: frame.minY + point.y)
    }
}
