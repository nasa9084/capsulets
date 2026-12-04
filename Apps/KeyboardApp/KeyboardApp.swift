import SwiftUI

/// A keyboard-only app (split out of Capsulets). It shows the same screen as Capsulets' "Keyboard" tab
@main
struct KeyboardApp: App {
    var body: some Scene {
        WindowGroup {
            KeyboardGuideView()
        }
    }
}
