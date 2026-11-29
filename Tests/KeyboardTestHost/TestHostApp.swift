import SwiftUI

/// キーボードのテスト用のアプリ（配布はしない）。
/// キーボード拡張機能と同じ画面とロジックを、ふつうのアプリの中に置いて、テストから操作できるようにする
@main
struct KeyboardTestHostApp: App {
    var body: some Scene {
        WindowGroup {
            HostView()
        }
    }
}

struct HostView: View {
    @StateObject private var state = KeyboardState()
    @StateObject private var proxy = FakeTextProxy()

    var body: some View {
        VStack(spacing: 8) {
            // テストから読めるよう、確定した文字と変換中の文字を別々に出す
            // 改行とカーソルの位置がテストから読めるよう、改行は ⏎、カーソルは | で出す
            Text("C:\((proxy.before + "|" + proxy.after).replacingOccurrences(of: "\n", with: "⏎"))")
                .accessibilityIdentifier("committed")
            Text("M:\(proxy.marked)")
                .accessibilityIdentifier("marked")
            Button("リセット") {
                state.commitAsIs()
                proxy.reset()
            }
            .accessibilityIdentifier("reset")
            Spacer()
            KeyboardView(state: state)
                .frame(height: KeyboardView.totalHeight)
                .background(Color(uiColor: .secondarySystemBackground))
        }
        .onAppear {
            state.proxyOverride = proxy
            // UI テストから、最初に入っている文字とクリップボードの中身を渡せるようにする
            let environment = ProcessInfo.processInfo.environment
            proxy.reset(before: environment["TEXT_BEFORE"] ?? "", after: environment["TEXT_AFTER"] ?? "")
            if let clipboard = environment["CLIPBOARD"] {
                UIPasteboard.general.string = clipboard
                state.hasFullAccessOverride = true
            }
            state.reloadSettings()
        }
    }
}
