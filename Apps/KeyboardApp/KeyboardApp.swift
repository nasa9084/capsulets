import SwiftUI

/// キーボードだけのアプリ（Capsulets から分けたもの）。中身は Capsulets の「キーボード」タブと同じ画面
@main
struct KeyboardApp: App {
    var body: some Scene {
        WindowGroup {
            KeyboardGuideView()
        }
    }
}
