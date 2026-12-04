import Foundation

/// ユーザー辞書の 1 語（アプリで登録し、キーボード拡張機能が変換候補に出す）
struct UserDictionaryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    /// 変換したときに出る文字（表記）
    var word: String
    /// よみ（ひらがな）
    var reading: String

    /// 同じ単語かどうか（表記とよみが両方同じ）
    func isSameWord(as other: UserDictionaryEntry) -> Bool {
        word == other.word && reading == other.reading
    }
}

/// ユーザー辞書の決まりごと（入力の確かめ方・保存の形）。画面にもキーボードにも依らないので、ユニットテストできる
enum UserDictionary {
    /// 登録できる数
    static let maxEntries = 1000
    /// 単語の文字数の上限
    static let maxWordLength = 50
    /// よみの文字数の上限（このキーボードで一度に打つには十分な長さ）
    static let maxReadingLength = 30
    static let currentVersion = 1

    enum ValidationError: LocalizedError, Equatable {
        case emptyWord
        case emptyReading
        case wordTooLong
        case readingTooLong
        case wordHasLineBreak
        case readingCharacters
        case duplicate
        case tooMany

        var errorDescription: String? {
            switch self {
            case .emptyWord: "単語を入れてください。"
            case .emptyReading: "よみを入れてください。"
            case .wordTooLong: "単語は\(UserDictionary.maxWordLength)文字までです。"
            case .readingTooLong: "よみは\(UserDictionary.maxReadingLength)文字までです。"
            case .wordHasLineBreak: "単語に改行やタブは入れられません。"
            case .readingCharacters: "よみは、ひらがな（と「ー」）で入れてください。カタカナはひらがなに直して登録します。"
            case .duplicate: "同じ単語とよみが、もう登録されています。"
            case .tooMany: "登録できるのは\(UserDictionary.maxEntries)語までです。"
            }
        }
    }

    // MARK: - 入力を整える

    /// 単語: 前後の空白を取る
    static func normalizedWord(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// よみ: 前後の空白を取り、半角カナは全角に、カタカナはひらがなに直す
    static func normalizedReading(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 半角カナ（ｶﾅ）を全角にする。濁点つきの半角カナも 1 文字にまとまる
        let fullWidth = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? trimmed
        let scalars = fullWidth.unicodeScalars.map { scalar -> Unicode.Scalar in
            // カタカナ（ァ〜ヶ）をひらがな（ぁ〜ゖ）にする
            if (0x30A1...0x30F6).contains(scalar.value), let hiragana = Unicode.Scalar(scalar.value - 0x60) {
                return hiragana
            }
            return scalar
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// よみに使える文字か。このキーボードで入力中（変換できる状態）に打てるのは、ひらがなと「ー」だけ。
    /// 英字・数字・記号は入力中にならず、そのまま入るので、よみにしても変換候補に出せない
    static func isReadingCharacter(_ scalar: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(scalar.value) || scalar == "ー"
    }

    // MARK: - 確かめる

    /// 入力された単語とよみを確かめて、登録する形にする。
    /// existing: 今の一覧。editingID: 編集中の語の ID（自分自身とは重複扱いしない。新しく足すときは nil）
    static func validate(
        word rawWord: String, reading rawReading: String,
        existing: [UserDictionaryEntry], editingID: UUID? = nil
    ) -> Result<UserDictionaryEntry, ValidationError> {
        let word = normalizedWord(rawWord)
        let reading = normalizedReading(rawReading)
        if let error = check(word: word, reading: reading) {
            return .failure(error)
        }
        let others = existing.filter { $0.id != editingID }
        let entry = UserDictionaryEntry(id: editingID ?? UUID(), word: word, reading: reading)
        if others.contains(where: { $0.isSameWord(as: entry) }) {
            return .failure(.duplicate)
        }
        if editingID == nil, others.count >= maxEntries {
            return .failure(.tooMany)
        }
        return .success(entry)
    }

    /// 整えたあとの単語とよみを確かめる（重複と数は見ない）
    static func check(word: String, reading: String) -> ValidationError? {
        if word.isEmpty { return .emptyWord }
        if reading.isEmpty { return .emptyReading }
        if word.count > maxWordLength { return .wordTooLong }
        if reading.count > maxReadingLength { return .readingTooLong }
        if word.contains(where: { $0.isNewline || $0 == "\t" }) { return .wordHasLineBreak }
        if !reading.unicodeScalars.allSatisfy(isReadingCharacter) { return .readingCharacters }
        return nil
    }

    // MARK: - 保存の形

    /// 保存する形。version を付けておき、あとで形を変えても読めるようにする
    private struct StoredFile: Codable {
        var version: Int
        var entries: [LossyEntry]
    }

    /// 1 語ずつ読む。読めない語があっても、ほかの語は読めるようにする
    private struct LossyEntry: Codable {
        var entry: UserDictionaryEntry?

        init(_ entry: UserDictionaryEntry) {
            self.entry = entry
        }

        init(from decoder: Decoder) throws {
            entry = try? UserDictionaryEntry(from: decoder)
        }

        func encode(to encoder: Encoder) throws {
            try entry?.encode(to: encoder)
        }
    }

    static func encode(_ entries: [UserDictionaryEntry]) -> Data? {
        try? JSONEncoder().encode(StoredFile(version: currentVersion, entries: entries.map(LossyEntry.init)))
    }

    /// 保存したものを読む。壊れた語・決まりに合わない語・重複は外し、数は上限までにする（読めなければ空）
    static func decode(_ data: Data) -> [UserDictionaryEntry] {
        guard let file = try? JSONDecoder().decode(StoredFile.self, from: data) else { return [] }
        return sanitized(file.entries.compactMap(\.entry))
    }

    /// 決まりに合う語だけにする（整え直し・重複と ID の重複を外す・数の上限）
    static func sanitized(_ entries: [UserDictionaryEntry]) -> [UserDictionaryEntry] {
        var result: [UserDictionaryEntry] = []
        var ids = Set<UUID>()
        for entry in entries {
            var entry = entry
            entry.word = normalizedWord(entry.word)
            entry.reading = normalizedReading(entry.reading)
            guard check(word: entry.word, reading: entry.reading) == nil,
                  !result.contains(where: { $0.isSameWord(as: entry) })
            else { continue }
            if !ids.insert(entry.id).inserted {
                entry.id = UUID()
                ids.insert(entry.id)
            }
            result.append(entry)
            if result.count >= maxEntries { break }
        }
        return result
    }

    /// 今の一覧の後ろに、まだない語だけを足したもの（上限まで）。足した数も返す
    static func merged(_ incoming: [UserDictionaryEntry], into existing: [UserDictionaryEntry]) -> (entries: [UserDictionaryEntry], added: Int) {
        var result = existing
        var added = 0
        for entry in sanitized(incoming) where !result.contains(where: { $0.isSameWord(as: entry) }) {
            guard result.count < maxEntries else { break }
            var entry = entry
            entry.id = UUID()
            result.append(entry)
            added += 1
        }
        return (result, added)
    }

    /// 変換エンジンに渡す形（表記と、カタカナのよみ）。変換エンジンはよみをカタカナで比べる
    static func converterEntries(_ entries: [UserDictionaryEntry]) -> [(word: String, katakanaReading: String)] {
        entries.map { entry in
            let katakana = entry.reading.unicodeScalars.map { scalar -> Unicode.Scalar in
                if (0x3041...0x3096).contains(scalar.value), let converted = Unicode.Scalar(scalar.value + 0x60) {
                    return converted
                }
                return scalar
            }
            return (entry.word, String(String.UnicodeScalarView(katakana)))
        }
    }
}

/// ユーザー辞書の保存先（アプリで編集し、キーボード拡張機能が読む。App Group の UserDefaults。
/// キーボードはフルアクセスがなくても App Group を読めるので、読むだけで使える）
enum UserDictionaryStore {
    private static let storage = CapsuletStorage(prefix: "keyboard")
    private static let key = "userDictionary"

    static func load() -> [UserDictionaryEntry] {
        guard let data = storage.defaults.data(forKey: storage.key(key)) else { return [] }
        return UserDictionary.decode(data)
    }

    static func save(_ entries: [UserDictionaryEntry]) {
        if let data = UserDictionary.encode(entries) {
            storage.defaults.set(data, forKey: storage.key(key))
        }
    }
}
