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
            Text("C:\(proxy.committed)")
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
        }
    }
}
