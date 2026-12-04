import Foundation

/// 変換の学習（どの候補を選んだかの記録）を消す手続き。
///
/// 学習はキーボード拡張機能の中（アプリからは触れない場所）にあるので、アプリは「消してほしい」という印だけを
/// App Group に書き、キーボードが次に出たときに、それを見て自分で消す。
/// - アプリ: requestedAt（頼んだ時刻）を App Group に書く
/// - キーボード: 自分の中に覚えている handledAt（最後に消した、頼まれた時刻）より新しい requestedAt があれば消し、
///   handledAt を requestedAt にする。同じ頼みで 2 回消すことはなく、消し終えるまでは次に出たときにまた試す
/// - キーボードにフルアクセスがあれば、消したことを doneAt として App Group に書く（アプリが「消しました」と出せる）。
///   フルアクセスがないと App Group に書けないので、アプリには消したかどうかは分からない
enum LearningReset {
    private static let storage = CapsuletStorage(prefix: "keyboard")
    private static let requestedKey = "learningResetRequestedAt"
    private static let doneKey = "learningResetDoneAt"
    /// キーボード拡張機能だけが読む場所（拡張機能自身の UserDefaults）に置くキー
    static let handledKey = "keyboard.learningResetHandledAt"
    static let attemptsKey = "keyboard.learningResetAttempts"
    /// 消すのに失敗し続けたときに、あきらめるまでの回数（同じ頼みでずっと試し続けないように）
    static let maxAttempts = 3

    // MARK: - アプリ側

    /// 消すよう頼む。頼んだ時刻を返す
    @discardableResult
    static func request(now: Date = Date()) -> Double {
        let time = now.timeIntervalSince1970
        storage.defaults.set(time, forKey: storage.key(requestedKey))
        return time
    }

    static var requestedAt: Double? {
        value(storage.defaults.double(forKey: storage.key(requestedKey)))
    }

    static var doneAt: Double? {
        value(storage.defaults.double(forKey: storage.key(doneKey)))
    }

    /// キーボードが消し終えたことを書く（フルアクセスがないと書けないが、書けなくても困らない）
    static func markDone(_ requested: Double) {
        storage.defaults.set(requested, forKey: storage.key(doneKey))
    }

    private static func value(_ number: Double) -> Double? {
        number > 0 && number.isFinite ? number : nil
    }

    // MARK: - 決まりごと（ユニットテストできるよう、値だけで決める）

    /// いま消すべきか。頼まれていて、まだその頼みを済ませていなければ消す。入力中は消さない（次に出たときに消す）
    static func shouldReset(requested: Double?, handled: Double?, isComposing: Bool) -> Bool {
        guard let requested, !isComposing else { return false }
        return requested > (handled ?? 0)
    }

    /// アプリに出す状態
    enum Status: Equatable {
        /// 頼んでいない
        case none
        /// 頼んだが、消したかどうかはまだ分からない（キーボードを次に開いたときに消える）
        case pending(Date)
        /// キーボードが消した（フルアクセスがあるときだけ分かる）
        case done(Date)
    }

    static func status(requested: Double?, done: Double?) -> Status {
        guard let requested else { return .none }
        if let done, done >= requested {
            return .done(Date(timeIntervalSince1970: requested))
        }
        return .pending(Date(timeIntervalSince1970: requested))
    }

    /// 学習のファイルか。変換エンジン（AzooKeyKanaKanjiConverter 0.11.2）の LongTermLearningMemory.reset と同じ並び
    /// （学習データ・書きかけの一時ファイル・.pause・古い版の学習ファイル）
    static func isLearningFile(_ name: String) -> Bool {
        let suffixes = [
            ".loudstxt3", ".loudschars2", ".memorymetadata", ".louds",
            ".loudstxt3.2", ".loudschars2.2", ".memorymetadata.2", ".louds.2",
            ".pause", "learningMemory.txt",
        ]
        return suffixes.contains { name.hasSuffix($0) }
    }

    /// 学習の置き場所の中の、学習のファイルを消す。消した数を返す
    static func removeLearningFiles(in directory: URL) throws -> Int {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return 0 }
        var removed = 0
        for file in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where isLearningFile(file.lastPathComponent) {
            try fileManager.removeItem(at: file)
            removed += 1
        }
        return removed
    }
}
