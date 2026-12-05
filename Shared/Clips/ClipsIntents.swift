import AppIntents

/// Save a text to the clip notebook. In Shortcuts, pipe "Get Clipboard" into this.
/// Lives in Shared/Clips so that every app target (Capsulets, CapsuletsLite and the test host) compiles it
struct SaveClipIntent: AppIntent {
    static let title: LocalizedStringResource = "クリップ帳に保存"
    static let description = IntentDescription("テキストをクリップ帳に保存します。同じテキストがあれば先頭に移します。")
    static let openAppWhenRun = false

    @Parameter(title: "テキスト")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$text)をクリップ帳に保存")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        try ClipsStore.saveFromIntent(text)
        return .result(dialog: "クリップ帳に保存しました")
    }
}

/// Return the newest clip's text (pinned or not) as a result other shortcut actions can use
struct GetLatestClipIntent: AppIntent {
    static let title: LocalizedStringResource = "最新のクリップを取得"
    static let description = IntentDescription("クリップ帳でいちばん新しいクリップのテキストを返します。")
    static let openAppWhenRun = false

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = try ClipsStore.latestTextForIntent()
        return .result(value: text)
    }
}

struct ClipsShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SaveClipIntent(),
            phrases: [
                "\(.applicationName)のクリップ帳に保存",
                "\(.applicationName)でクリップを保存",
            ],
            shortTitle: "クリップ帳に保存",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: GetLatestClipIntent(),
            phrases: [
                "\(.applicationName)で最新のクリップを取得",
                "\(.applicationName)の最新のクリップ",
            ],
            shortTitle: "最新のクリップを取得",
            systemImageName: "doc.on.clipboard.fill"
        )
    }
}
