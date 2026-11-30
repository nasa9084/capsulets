import SwiftUI

/// キーボードのテスト用のアプリ（配布はしない）。
/// キーボード拡張機能と同じ画面とロジックを、ふつうのアプリの中に置いて、テストから操作できるようにする
@main
struct KeyboardTestHostApp: App {
    init() {
        // 画面（KeyboardState）を作る前に、前回のテストで変わった設定を元に戻し、UI テストが渡した設定を入れる
        TestSettings.apply(ProcessInfo.processInfo.environment)
    }

    var body: some Scene {
        WindowGroup {
            HostView()
        }
    }
}

/// UI テストから起動時に渡す設定（環境変数）。渡さなかったものは既定の値に戻す
enum TestSettings {
    static func apply(_ environment: [String: String]) {
        let defaults = UserDefaults.standard
        // LAYOUT: flick / qwerty（前回使っていた配列を覚える仕組みがあるので、毎回決める）
        defaults.set(environment["LAYOUT"] ?? "flick", forKey: "keyboard.layout")
        // RECENT_EMOJI: 最近使った絵文字（| 区切り）。なければ空にする
        let recents = environment["RECENT_EMOJI"].map { $0.split(separator: "|").map(String.init) } ?? []
        defaults.set(recents, forKey: "keyboard.recentEmoji")

        KeyboardSettings.accentColor = environment["ACCENT"] ?? KeyboardSettings.defaultAccentColor
        KeyboardSettings.wideAlignment = environment["WIDE_ALIGNMENT"].flatMap(KeyboardSettings.WideAlignment.init(rawValue:)) ?? .center
        KeyboardSettings.deleteFlickDistance =
            environment["DELETE_FLICK_DISTANCE"].flatMap(Double.init) ?? KeyboardSettings.defaultDeleteFlickDistance
        // SNIPPETS: 定型文（| 区切り、改行は ⏎）
        let snippets = environment["SNIPPETS"].map {
            $0.split(separator: "|").map { Snippet(text: $0.replacingOccurrences(of: "⏎", with: "\n")) }
        } ?? []
        SnippetStore.save(snippets)
    }
}

/// UI テストの「リセット」で、起動し直したのと同じ状態に戻す（起動し直すより速い）。
/// キーボードの状態と入力欄を作り直し、起動時の設定をもう一度入れる
struct HostView: View {
    @State private var session = 0

    var body: some View {
        HostContent {
            TestSettings.apply(ProcessInfo.processInfo.environment)
            session += 1
        }
        .id(session)
    }
}

struct HostContent: View {
    let reset: () -> Void
    @StateObject private var state = KeyboardState()
    @StateObject private var proxy = FakeTextProxy()

    /// HOST_WIDTH: キーボードを置く幅（iPhone Duo の内側の画面のような、広い画面を試すため）。
    /// 画面より広いときは、画面の幅に収まるよう縮めて表示する
    private let hostWidth = ProcessInfo.processInfo.environment["HOST_WIDTH"].flatMap(Double.init).map { CGFloat($0) }

    var body: some View {
        VStack(spacing: 8) {
            // テストから読めるよう、確定した文字と変換中の文字を別々に出す
            // 改行とカーソルの位置がテストから読めるよう、改行は ⏎、カーソルは | で出す
            Text("C:\((proxy.before + "|" + proxy.after).replacingOccurrences(of: "\n", with: "⏎"))")
                .accessibilityIdentifier("committed")
            Text("M:\(proxy.marked)")
                .accessibilityIdentifier("marked")
            HStack {
                Button("リセット") {
                    state.commitAsIs()
                    reset()
                }
                .accessibilityIdentifier("reset")
                // LINE などで、未確定のまま送信してアプリが入力欄を空にしたときのまね
                Button("送信して空にする") {
                    proxy.clearByHostApp()
                    state.handleExternalTextChange()
                }
                .accessibilityIdentifier("host-clear")
            }
            Spacer()
            keyboard
                // キーボードを置いた範囲。広い画面のテストで、キーの位置をこの範囲からの位置で測る
                .background(
                    Rectangle()
                        .fill(Color(uiColor: .secondarySystemBackground))
                        .accessibilityElement()
                        .accessibilityLabel("キーボードの範囲")
                        .accessibilityIdentifier("keyboard-area")
                )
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

    @ViewBuilder private var keyboard: some View {
        if let hostWidth {
            let scale = min(1, UIScreen.main.bounds.width / hostWidth)
            KeyboardView(state: state)
                .frame(width: hostWidth, height: KeyboardView.totalHeight)
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: hostWidth * scale, height: KeyboardView.totalHeight * scale, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            KeyboardView(state: state)
                .frame(height: KeyboardView.totalHeight)
        }
    }
}
