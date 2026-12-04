import SwiftUI

/// An app for keyboard tests (not distributed).
/// It puts the same screen and logic as the keyboard extension in an ordinary app so tests can operate it
@main
struct KeyboardTestHostApp: App {
    init() {
        // Before building the screen (KeyboardState), restore settings changed by the previous test and apply the settings the UI test passed
        TestSettings.apply(ProcessInfo.processInfo.environment)
    }

    var body: some Scene {
        WindowGroup {
            HostView()
        }
    }
}

/// Settings passed from the UI test at launch (environment variables). Anything not passed returns to its default value
enum TestSettings {
    static func apply(_ environment: [String: String]) {
        let defaults = UserDefaults.standard
        // LAYOUT: flick / qwerty (there is a mechanism that remembers the last layout used, so decide it every time)
        defaults.set(environment["LAYOUT"] ?? "flick", forKey: "keyboard.layout")
        // RECENT_EMOJI: recently used emoji (separated by |). Empty if absent
        let recents = environment["RECENT_EMOJI"].map { $0.split(separator: "|").map(String.init) } ?? []
        defaults.set(recents, forKey: "keyboard.recentEmoji")

        KeyboardSettings.accentColor = environment["ACCENT"] ?? KeyboardSettings.defaultAccentColor
        KeyboardSettings.wideAlignment = environment["WIDE_ALIGNMENT"].flatMap(KeyboardSettings.WideAlignment.init(rawValue:)) ?? .center
        KeyboardSettings.deleteFlickDistance =
            environment["DELETE_FLICK_DISTANCE"].flatMap(Double.init) ?? KeyboardSettings.defaultDeleteFlickDistance
        // SNIPPETS: snippets (separated by |, newlines written as ⏎)
        let snippets = environment["SNIPPETS"].map {
            $0.split(separator: "|").map { Snippet(text: $0.replacingOccurrences(of: "⏎", with: "\n")) }
        } ?? []
        SnippetStore.save(snippets)
    }
}

/// The UI test's "reset" returns to the same state as a relaunch (faster than relaunching).
/// It rebuilds the keyboard state and the text field, and applies the launch settings again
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

    /// HOST_WIDTH: the width in which to place the keyboard (to try a wide screen such as the inner screen of the iPhone Duo).
    /// If wider than the screen, it is shrunk to fit the screen width
    private let hostWidth = ProcessInfo.processInfo.environment["HOST_WIDTH"].flatMap(Double.init).map { CGFloat($0) }

    var body: some View {
        VStack(spacing: 8) {
            // Show committed text and composing text separately so tests can read them
            // Show newlines as ⏎ and the cursor as | so tests can read newlines and the cursor position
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
                // Imitates when the app empties the text field after sending without committing, such as in LINE
                Button("送信して空にする") {
                    proxy.clearByHostApp()
                    state.handleExternalTextChange()
                }
                .accessibilityIdentifier("host-clear")
            }
            Spacer()
            keyboard
                // The area where the keyboard is placed. In wide-screen tests, key positions are measured from this area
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
            // Let the UI test pass the initial text and the clipboard contents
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
