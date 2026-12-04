import Foundation

/// Turn the keyboard's snippets and settings into a single JSON file (used when carrying over to another app).
///
/// Since version 2, it also includes the user dictionary (registered words). Version 1 files (without words) can still be imported.
///
/// What it does not include:
/// - Conversion learning (frequently chosen conversions). It lives where only the keyboard extension can read, and the app cannot read it.
///   Its contents are a record of the words typed, so it is not exported as a file
/// - The flick / QWERTY switch and recently used emoji. These also exist only inside the keyboard extension
struct KeyboardBackup: Codable, Equatable {
    struct Settings: Codable, Equatable {
        var accentColor: String?
        var wideAlignment: String?
        var deleteFlickDistance: Double?
    }

    /// A marker so that it is not mistaken for another data file
    var kind = "keyboard"
    var version = KeyboardBackup.currentVersion
    var exportedAt: Double
    var snippets: [String]
    var settings: Settings
    /// Registered words (not in version 1 files)
    var userDictionary: [Word]? = nil

    /// The shape of a word put in the file (no ID; one is assigned again on import)
    struct Word: Codable, Equatable {
        var word: String
        var reading: String
    }

    static let currentVersion = 2
    /// Maximum size of a file to import
    static let maxFileSize = 5 * 1024 * 1024
    static let maxSnippets = 1000
    /// Maximum number of characters per snippet
    static let maxSnippetLength = 10000

    /// The current snippets and settings
    static func current(date: Date = Date()) -> KeyboardBackup {
        KeyboardBackup(
            exportedAt: date.timeIntervalSince1970,
            snippets: SnippetStore.load().map(\.text),
            settings: Settings(
                accentColor: KeyboardSettings.accentColor,
                wideAlignment: KeyboardSettings.wideAlignment.rawValue,
                deleteFlickDistance: KeyboardSettings.deleteFlickDistance
            ),
            userDictionary: UserDictionaryStore.load().map { Word(word: $0.word, reading: $0.reading) }
        )
    }

    func fileData() throws -> Data {
        try BackupFile.encoder().encode(self)
    }

    /// Validate the imported file and turn it into a form that is safe to save.
    /// Setting values that are not among the choices are not imported (the current setting is kept)
    static func decode(_ data: Data) throws -> KeyboardBackup {
        let notBackup = BackupFile.ReadError.notBackup("キーボード")
        guard var backup = try? JSONDecoder().decode(KeyboardBackup.self, from: data),
              backup.kind == "keyboard", backup.version >= 1
        else { throw notBackup }
        guard backup.version <= currentVersion else { throw BackupFile.ReadError.newerVersion }
        guard backup.snippets.count <= maxSnippets,
              backup.snippets.allSatisfy({ $0.count <= maxSnippetLength })
        else { throw notBackup }
        // Reject a file with too many words. Words that violate the rules and duplicates are not imported
        if let words = backup.userDictionary {
            guard words.count <= UserDictionary.maxEntries else { throw notBackup }
            backup.userDictionary = UserDictionary.sanitized(words.map { UserDictionaryEntry(word: $0.word, reading: $0.reading) })
                .map { Word(word: $0.word, reading: $0.reading) }
        }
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

    /// The number of snippets not yet present (those with the same text)
    func newSnippetCount(existing: [Snippet]) -> Int {
        mergedSnippets(into: existing).count - existing.count
    }

    /// The current snippets followed by only the snippets not yet present (existing snippets are not deleted)
    func mergedSnippets(into existing: [Snippet]) -> [Snippet] {
        var texts = Set(existing.map(\.text))
        var result = existing
        for text in snippets where texts.insert(text).inserted {
            result.append(Snippet(text: text))
        }
        return result
    }

    private var dictionaryEntries: [UserDictionaryEntry] {
        (userDictionary ?? []).map { UserDictionaryEntry(word: $0.word, reading: $0.reading) }
    }

    /// The number of words not yet present (words with the same written form and reading are considered present). Those beyond the limit are not counted
    func newWordCount(existing: [UserDictionaryEntry]) -> Int {
        UserDictionary.merged(dictionaryEntries, into: existing).added
    }

    /// Add the snippets and words and replace the settings (existing snippets and words are not deleted)
    func apply() {
        SnippetStore.save(mergedSnippets(into: SnippetStore.load()))
        if userDictionary != nil {
            UserDictionaryStore.save(UserDictionary.merged(dictionaryEntries, into: UserDictionaryStore.load()).entries)
        }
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
