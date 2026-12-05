import SwiftUI
import UIKit

/// The keyboard extension's entry point. Hosts the SwiftUI keyboard screen
final class KeyboardViewController: UIInputViewController {
    /// Created right before the keyboard is first shown, not with the controller.
    /// iOS creates and loads keyboard controllers it never shows, and keeps some of them alive for the life of the process
    /// (they are never released, so nothing here can free them). Those must not each hold a KeyboardState
    private var state: KeyboardState?
    /// The keyboard screen. It may remain on the iOS side after closing, so on termination empty its contents and release the state
    private var host: UIHostingController<AnyView>?
    /// Measure the time from loading to display
    private var loadedAt = Date()

    override func viewDidLoad() {
        super.viewDidLoad()
        loadedAt = Date()
        KeyboardLog.sessionStarted()
        KeyboardLog.add("読み込み（フルアクセス: \(hasFullAccess ? "オン" : "オフ")）")
        Self.register(self)
        Self.lastLoadedAt = Date()
        KeyboardLog.add("キーボード画面の生きている数: \(Self.liveControllerCount)（表示中 \(Self.visibleCount)、この画面: \(Self.shortID(self))）")

        // Put the contents in right before display (iOS may create and keep keyboards that are never shown, so keep that lightweight)
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        self.host = host
        host.view.backgroundColor = .clear
        // Keep the contents from being pushed down by the margin (safe area) iOS takes at the top of the keyboard
        host.safeAreaRegions = []
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        host.didMove(toParent: self)

        // Decide the height ourselves (so it is not stretched to iOS's default height)
        (view as? UIInputView)?.allowsSelfSizing = true
        let height = view.heightAnchor.constraint(equalToConstant: KeyboardView.totalHeight)
        height.priority = UILayoutPriority(999)
        height.isActive = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        #if DEBUG
        // Which controller is shown (a crash while reading the proxy below leaves no other line)
        KeyboardLog.add("表示を開始する画面: \(Self.shortID(self))（生きている画面: \(Self.liveControllers.map { Self.shortID($0) }.joined(separator: ", "))）")
        #endif
        let proxy = textDocumentProxy
        let contentType = proxy.textContentType.map { $0?.rawValue ?? "なし" } ?? "なし"
        KeyboardLog.add("表示の準備（入力欄の種類: \(Self.keyboardTypeName(proxy.keyboardType ?? .default))、内容: \(contentType)）")
        let state = makeStateIfNeeded()
        if !isShowingKeyboard {
            isShowingKeyboard = true
            host?.rootView = AnyView(KeyboardView(state: state))
        }
        KeyboardLog.keyboardShown()
        state.reloadSettings()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let elapsed = Int(Date().timeIntervalSince(loadedAt) * 1000)
        KeyboardLog.add("表示（読み込みから \(elapsed)ms、高さ \(Int(view.bounds.height))pt）")
        stopDelayingTouches()
    }

    private func makeStateIfNeeded() -> KeyboardState {
        if let state {
            return state
        }
        let state = KeyboardState()
        state.controller = self
        state.needsGlobeKey = needsInputModeSwitchKey
        self.state = state
        return state
    }

    /// To distinguish gestures at the screen edge (such as the swipe-back), iOS withholds touches near the edge for a while.
    /// If the finger lifts during that time, the "press" arrives late and the left-edge candidate and keys respond poorly, so keep it from delaying them
    private func stopDelayingTouches() {
        guard let recognizers = view.window?.gestureRecognizers else { return }
        var changed = 0
        for recognizer in recognizers where recognizer.delaysTouchesBegan {
            recognizer.delaysTouchesBegan = false
            changed += 1
        }
        if changed > 0 {
            KeyboardLog.add("端のタッチを遅らせる設定を \(changed) 個オフにした")
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // A warning arrives simultaneously for as many keyboards as remain, so log only once every 5 seconds overall
        if Date().timeIntervalSince(Self.lastMemoryWarningLog) > 5 {
            Self.lastMemoryWarningLog = Date()
            KeyboardLog.add("⚠️ iOS からメモリ不足の警告")
        }
        state?.releaseMemory(reason: "メモリ不足の警告", includingConverter: true)
    }

    private static var lastMemoryWarningLog = Date.distantPast

    private final class WeakController {
        weak var value: KeyboardViewController?
        init(_ value: KeyboardViewController) { self.value = value }
    }

    /// Every loaded keyboard controller that is still alive (weak, so a released one drops out by itself)
    private static var controllers: [WeakController] = []
    /// When a keyboard controller was last loaded (one that is about to be shown has not appeared yet)
    private static var lastLoadedAt = Date.distantPast

    private static func register(_ controller: KeyboardViewController) {
        controllers.removeAll { $0.value == nil || $0.value === controller }
        controllers.append(WeakController(controller))
    }

    private static var liveControllers: [KeyboardViewController] {
        controllers.removeAll { $0.value == nil }
        return controllers.compactMap(\.value)
    }

    /// A short identifier of a controller for the log
    private static func shortID(_ controller: KeyboardViewController) -> String {
        String(UInt(bitPattern: ObjectIdentifier(controller).hashValue) & 0xFFFFF, radix: 16)
    }

    /// The number of loaded keyboard controllers still alive (shown or not)
    static var liveControllerCount: Int { liveControllers.count }

    /// The number of keyboards currently displayed. Worked out from the live controllers each time instead of a counter,
    /// so a controller released without viewDidDisappear (or any missed callback) cannot leave it off by one
    static var visibleCount: Int {
        liveControllers.filter { $0.isShowingKeyboard }.count
    }
    /// If memory exceeds this at close, terminate the keyboard so it relaunches clean next time (the limit is about 150MB)
    private static let restartThresholdMB: Double = 90
    private var isShowingKeyboard = false

    /// When the text field's contents change on the app's side (for example, the field is emptied after sending)
    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        state?.handleExternalTextChange()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // On devices without a home button iOS shows the globe key below, so we do not show our own.
        // Read it on every layout even before the state exists (a controller that is not shown yet), as before the state was created lazily.
        // When this read was skipped, the first read of the text document proxy happened in viewWillAppear, and there UIKit crashed now and then
        // inside -[_UITextDocumentInterface _controllerState] (unrecognized selector: it messages a freed object) in the extension E2E tests
        let needsGlobeKey = needsInputModeSwitchKey
        if let state, state.needsGlobeKey != needsGlobeKey {
            state.needsGlobeKey = needsGlobeKey
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        KeyboardLog.add("閉じる")
        // If the keyboard closes while composing, commit as hiragana
        state?.commitAsIs()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        KeyboardLog.add("閉じた（生きている数: \(KeyboardState.liveCount)）")
        KeyTouchStats.flush()
        state?.releaseMemory(reason: "閉じた", includingConverter: false)
        // iOS may keep this screen after closing, so detach the SwiftUI contents
        if isShowingKeyboard {
            isShowingKeyboard = false
            clearContent()
        }
        KeyboardLog.sessionEnded(visibleCount: Self.visibleCount)
        Self.restartIfMemoryIsHigh()
    }

    /// If memory has grown too much, make sure no keyboard is displayed and then terminate the process.
    /// iOS relaunches it clean the next time a keyboard opens, which is safer than being force-killed while typing
    private static func restartIfMemoryIsHigh() {
        guard let mb = KeyboardLog.memoryMB(), mb > restartThresholdMB else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            guard let mb = KeyboardLog.memoryMB(), mb > restartThresholdMB else { return }
            guard visibleCount == 0 else {
                KeyboardLog.add("メモリが \(Int(mb))MB だが、表示中のキーボードがある（\(visibleCount)）ので終了を見送る")
                return
            }
            // A keyboard loaded just now has not called viewWillAppear yet, but is about to be shown
            guard Date().timeIntervalSince(lastLoadedAt) > 2 else {
                KeyboardLog.add("メモリが \(Int(mb))MB だが、読み込んだばかりのキーボードがあるので終了を見送る")
                return
            }
            KeyboardLog.add("メモリが \(Int(mb))MB まで増えたので、キーボードを終了して起動し直す")
            KeyboardLog.sessionEnded(visibleCount: 0)
            KeyboardLog.flush()
            exit(0)
        }
    }

    /// Empty the SwiftUI contents and have it take effect immediately.
    /// Merely changing rootView can be slow to take effect for views not on screen, leaving the old view tree (which holds the state) behind
    private func clearContent() {
        guard let host else { return }
        host.rootView = AnyView(EmptyView())
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
    }

    /// The kind of keyboard the text field asks for (iOS may switch to the standard keyboard for fields such as phone numbers)
    private static func keyboardTypeName(_ type: UIKeyboardType) -> String {
        switch type {
        case .default: "標準"
        case .asciiCapable: "英数字"
        case .numbersAndPunctuation: "数字と記号"
        case .URL: "URL"
        case .numberPad: "数字"
        case .phonePad: "電話番号"
        case .namePhonePad: "名前と電話番号"
        case .emailAddress: "メールアドレス"
        case .decimalPad: "小数"
        case .twitter: "Twitter"
        case .webSearch: "Web 検索"
        case .asciiCapableNumberPad: "英数字の数字"
        @unknown default: "その他(\(type.rawValue))"
        }
    }

    deinit {
        KeyboardLog.add("終了")
        // If the screen (SwiftUI) stays alive holding the state, the conversion engine stays in memory with it.
        // Empty the screen's contents and release the large things the state holds first
        MainActor.assumeIsolated {
            // The displayed count needs no update: this controller is already gone from the weak registry
            isShowingKeyboard = false
            clearContent()
            // Detach the SwiftUI container itself from the screen. Even if iOS keeps this keyboard screen, do not leave the contents (the view tree holding the state)
            if let host {
                host.willMove(toParent: nil)
                host.view.removeFromSuperview()
                host.removeFromParent()
            }
            host = nil
            state?.tearDown()
            Self.restartIfMemoryIsHigh()
        }
        KeyboardLog.sessionEnded(visibleCount: Self.visibleCount)
    }
}
