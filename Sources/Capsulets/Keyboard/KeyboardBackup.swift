import Foundation

/// キーボードの定型文と設定を 1 つの JSON ファイルにする（別のアプリへ引き継ぐときに使う）。
///
/// 入れないもの:
/// - 変換の学習（よく選ぶ変換）。キーボード拡張機能だけが読める場所にあり、アプリからは読めない。
///   中身は打った言葉の記録なので、ファイルにして外に出すことはしない
/// - フリック / QWERTY の切り替えと、最近使った絵文字。これもキーボード拡張機能の中にだけある
struct KeyboardBackup: Codable, Equatable {
    struct Settings: Codable, Equatable {
        var accentColor: String?
        var wideAlignment: String?
        var deleteFlickDistance: Double?
    }

    /// ほかのデータのファイルと取り違えないための印
    var kind = "keyboard"
    var version = KeyboardBackup.currentVersion
    var exportedAt: Double
    var snippets: [String]
    var settings: Settings

    static let currentVersion = 1
    /// 読み込むファイルの大きさの上限
    static let maxFileSize = 5 * 1024 * 1024
    static let maxSnippets = 1000
    /// 定型文 1 つあたりの文字数の上限
    static let maxSnippetLength = 10000

    /// 今の定型文と設定
    static func current(date: Date = Date()) -> KeyboardBackup {
        KeyboardBackup(
            exportedAt: date.timeIntervalSince1970,
            snippets: SnippetStore.load().map(\.text),
            settings: Settings(
                accentColor: KeyboardSettings.accentColor,
                wideAlignment: KeyboardSettings.wideAlignment.rawValue,
                deleteFlickDistance: KeyboardSettings.deleteFlickDistance
            )
        )
    }

    func fileData() throws -> Data {
        try BackupFile.encoder().encode(self)
    }

    /// 読み込んだファイルを確かめて、保存してよい形にする。
    /// 選択肢にない設定の値は読み込まない（今の設定のままにする）
    static func decode(_ data: Data) throws -> KeyboardBackup {
        let notBackup = BackupFile.ReadError.notBackup("キーボード")
        guard var backup = try? JSONDecoder().decode(KeyboardBackup.self, from: data),
              backup.kind == "keyboard", backup.version >= 1
        else { throw notBackup }
        guard backup.version <= currentVersion else { throw BackupFile.ReadError.newerVersion }
        guard backup.snippets.count <= maxSnippets,
              backup.snippets.allSatisfy({ $0.count <= maxSnippetLength })
        else { throw notBackup }
        backup.version = currentVersion
        backup.snippets = backup.snippets.filter { !$0.isEmpty }
        if let color = backup.settings.accentColor,
           !KeyboardSettings.accentColorChoices.contains(where: { $0.hex == color }) {
            backup.settings.accentColor = nil
        }
        if let alignment = backup.settings.wideAlignment, KeyboardSettings.WideAlignment(rawValue: alignment) == nil {
            backup.settings.wideAlignment = nil
        }
        if let distance = backup.settings.deleteFlickDistance,
           !KeyboardSettings.deleteFlickDistanceChoices.contains(where: { $0.distance == distance }) {
            backup.settings.deleteFlickDistance = nil
        }
        return backup
    }

    /// まだない定型文（同じ文のもの）の数
    func newSnippetCount(existing: [Snippet]) -> Int {
        mergedSnippets(into: existing).count - existing.count
    }

    /// 今の定型文の後ろに、まだない定型文だけを足したもの（今の定型文は消さない）
    func mergedSnippets(into existing: [Snippet]) -> [Snippet] {
        var texts = Set(existing.map(\.text))
        var result = existing
        for text in snippets where texts.insert(text).inserted {
            result.append(Snippet(text: text))
        }
        return result
    }

    /// 定型文を足し、設定を置き換える
    func apply() {
        SnippetStore.save(mergedSnippets(into: SnippetStore.load()))
        if let color = settings.accentColor {
            KeyboardSettings.accentColor = color
        }
        if let alignment = settings.wideAlignment.flatMap(KeyboardSettings.WideAlignment.init(rawValue:)) {
            KeyboardSettings.wideAlignment = alignment
        }
        if let distance = settings.deleteFlickDistance {
            KeyboardSettings.deleteFlickDistance = distance
        }
    }
}
