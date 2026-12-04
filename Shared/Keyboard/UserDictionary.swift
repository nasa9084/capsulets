import Foundation

/// One word of the user dictionary (registered in the app and shown by the keyboard extension as a conversion candidate)
struct UserDictionaryEntry: Codable, Identifiable, Hashable {
    var id = UUID()
    /// The text that appears on conversion (the written form)
    var word: String
    /// The reading (hiragana)
    var reading: String

    /// Whether it is the same word (both written form and reading are the same)
    func isSameWord(as other: UserDictionaryEntry) -> Bool {
        word == other.word && reading == other.reading
    }
}

/// The rules of the user dictionary (how input is validated, and the saved format). Independent of both the screen and the keyboard, so it can be unit tested
enum UserDictionary {
    /// The number of words that can be registered
    static let maxEntries = 1000
    /// Maximum number of characters in a word
    static let maxWordLength = 50
    /// Maximum number of characters in a reading (long enough to type at once on this keyboard)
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

    // MARK: - Normalizing input

    /// Word: trim surrounding whitespace
    static func normalizedWord(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Reading: trim surrounding whitespace, convert half-width katakana to full-width, and katakana to hiragana
    static func normalizedReading(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Convert half-width katakana (ｶﾅ) to full-width. Half-width katakana with a voiced mark also combines into one character
        let fullWidth = trimmed.applyingTransform(.fullwidthToHalfwidth, reverse: true) ?? trimmed
        let scalars = fullWidth.unicodeScalars.map { scalar -> Unicode.Scalar in
            // Convert katakana (ァ〜ヶ) to hiragana (ぁ〜ゖ)
            if (0x30A1...0x30F6).contains(scalar.value), let hiragana = Unicode.Scalar(scalar.value - 0x60) {
                return hiragana
            }
            return scalar
        }
        return String(String.UnicodeScalarView(scalars))
    }

    /// Whether the characters can be used in a reading. While composing (in a convertible state) on this keyboard, only hiragana and "ー" can be typed.
    /// Letters, digits, and symbols do not become composing text and are entered as is, so even as a reading they could not appear as conversion candidates
    static func isReadingCharacter(_ scalar: Unicode.Scalar) -> Bool {
        (0x3041...0x3096).contains(scalar.value) || scalar == "ー"
    }

    // MARK: - Validating

    /// Validate the entered word and reading, and turn them into the form to register.
    /// existing: the current list. editingID: the ID of the word being edited (not treated as a duplicate of itself; nil when adding a new one)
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

    /// Validate the word and reading after normalizing (does not check duplicates or count)
    static func check(word: String, reading: String) -> ValidationError? {
        if word.isEmpty { return .emptyWord }
        if reading.isEmpty { return .emptyReading }
        if word.count > maxWordLength { return .wordTooLong }
        if reading.count > maxReadingLength { return .readingTooLong }
        if word.contains(where: { $0.isNewline || $0 == "\t" }) { return .wordHasLineBreak }
        if !reading.unicodeScalars.allSatisfy(isReadingCharacter) { return .readingCharacters }
        return nil
    }

    // MARK: - Saved format

    /// The format to save. Include a version so that it can still be read after the format changes later
    private struct StoredFile: Codable {
        var version: Int
        var entries: [LossyEntry]
    }

    /// Read one word at a time. Even if some word cannot be read, the others can still be read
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

    /// Read what was saved. Drop broken words, words that violate the rules, and duplicates, and cap the count at the limit (empty if it cannot be read)
    static func decode(_ data: Data) -> [UserDictionaryEntry] {
        guard let file = try? JSONDecoder().decode(StoredFile.self, from: data) else { return [] }
        return sanitized(file.entries.compactMap(\.entry))
    }

    /// Keep only words that satisfy the rules (re-normalize, remove duplicates and duplicate IDs, cap the count)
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

    /// The current list followed by only the words not already in it (up to the limit). Also returns the number added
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

    /// The form passed to the conversion engine (the written form and the reading in katakana). The conversion engine compares readings in katakana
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

/// Where the user dictionary is saved (edited in the app and read by the keyboard extension; App Group UserDefaults.
/// The keyboard can read the App Group even without Full Access, so it is usable just by reading)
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
