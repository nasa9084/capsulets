import XCTest
@testable import AppTestHost

/// Files for carrying data over to another app (Gohan Kuji and the keyboard)
enum ReadErrorKind: Equatable {
    case tooLarge, notBackup, newerVersion, other

    init(_ error: Error) {
        switch error as? BackupFile.ReadError {
        case .tooLarge: self = .tooLarge
        case .notBackup: self = .notBackup
        case .newerVersion: self = .newerVersion
        case nil: self = .other
        }
    }
}

func assertReadError<T>(
    _ kind: ReadErrorKind, _ expression: @autoclosure () throws -> T, _ message: String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    XCTAssertThrowsError(try expression(), message, file: file, line: line) { error in
        XCTAssertEqual(ReadErrorKind(error), kind, "\(message): \(error)", file: file, line: line)
    }
}

final class FortuneMealBackupTests: XCTestCase {
    private func data(_ export: FortuneMealStore.Export) throws -> Data {
        try JSONEncoder().encode(export)
    }

    private func export(meals: [Meal], presets: [Preset] = [], sortOrder: String? = nil, version: Int = 1) -> FortuneMealStore.Export {
        FortuneMealStore.Export(version: version, meals: meals, presets: presets, sortOrder: sortOrder)
    }

    func testRoundTrip() throws {
        let meals = [Meal(name: "カレー"), Meal(name: "そば", isSelected: false, place: "駅", memo: "大盛り")]
        let presets = [Preset(name: "さっぱり", mealIDs: [meals[1].id])]
        let file = try FortuneMealBackup.fileData(meals: meals, presets: presets, sortOrder: "added")
        let read = try FortuneMealBackup.decode(file)
        XCTAssertEqual(read.meals, meals)
        XCTAssertEqual(read.presets, presets)
        XCTAssertEqual(read.sortOrder, "added")
        XCTAssertEqual(read.version, FortuneMealBackup.currentVersion)
        XCTAssertEqual(FortuneMealBackup.summary(read), "候補2件、プリセット1件")
    }

    func testNewerVersionIsRejected() throws {
        assertReadError(.newerVersion, try FortuneMealBackup.decode(data(export(meals: [], version: 2))))
    }

    func testBrokenOrOldVersionIsNotBackup() throws {
        assertReadError(.notBackup, try FortuneMealBackup.decode(Data("not json".utf8)))
        assertReadError(.notBackup, try FortuneMealBackup.decode(Data("{}".utf8)))
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], version: 0))))
    }

    func testTooManyItemsIsNotBackup() throws {
        let many = (0...FortuneMealBackup.maxMeals).map { Meal(name: "\($0)") }
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: many))), "候補が多すぎる")
        let presets = (0...FortuneMealBackup.maxPresets).map { Preset(name: "\($0)", mealIDs: []) }
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: presets))), "プリセットが多すぎる")
        // Exactly at the limit can be read
        let limit = (0..<FortuneMealBackup.maxMeals).map { Meal(name: "\($0)") }
        XCTAssertEqual(try FortuneMealBackup.decode(data(export(meals: limit))).meals.count, FortuneMealBackup.maxMeals)
    }

    func testTextTooLongIsNotBackup() throws {
        let long = String(repeating: "あ", count: FortuneMealBackup.maxTextLength + 1)
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: long)]))), "名前")
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: "a", place: long)]))), "お店")
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: "a", memo: long)]))), "メモ")
        assertReadError(
            .notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: [Preset(name: long, mealIDs: [])]))), "プリセット名"
        )
        let justFits = String(repeating: "あ", count: FortuneMealBackup.maxTextLength)
        XCTAssertNoThrow(try FortuneMealBackup.decode(data(export(meals: [Meal(name: justFits)]))))
    }

    func testDuplicateIDsAreNotBackup() throws {
        let id = UUID()
        let meals = [Meal(id: id, name: "a"), Meal(id: id, name: "b")]
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: meals))), "候補の ID")
        let presetID = UUID()
        let presets = [Preset(id: presetID, name: "x", mealIDs: []), Preset(id: presetID, name: "y", mealIDs: [])]
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: presets))), "プリセットの ID")
    }

    func testPresetItemsPointingAtMissingMealsAreDropped() throws {
        let meal = Meal(name: "a")
        let preset = Preset(name: "p", mealIDs: [meal.id, UUID(), UUID()])
        let read = try FortuneMealBackup.decode(data(export(meals: [meal], presets: [preset])))
        XCTAssertEqual(read.presets.first?.mealIDs, [meal.id])
        XCTAssertEqual(read.presets.first?.id, preset.id)
    }

    func testUnknownSortOrderIsDropped() throws {
        XCTAssertNil(try FortuneMealBackup.decode(data(export(meals: [], sortOrder: "random"))).sortOrder)
        XCTAssertEqual(try FortuneMealBackup.decode(data(export(meals: [], sortOrder: "selectedFirst"))).sortOrder, "selectedFirst")
        XCTAssertNil(try FortuneMealBackup.decode(data(export(meals: []))).sortOrder)
    }
}

final class KeyboardBackupTests: XCTestCase {
    override func tearDown() {
        KeyboardSettings.accentColor = KeyboardSettings.defaultAccentColor
        KeyboardSettings.wideAlignment = .center
        KeyboardSettings.deleteFlickDistance = KeyboardSettings.defaultDeleteFlickDistance
        SnippetStore.save([])
        UserDictionaryStore.save([])
    }

    private func backup(
        kind: String = "keyboard", version: Int = 1, snippets: [String] = ["a"],
        settings: KeyboardBackup.Settings = .init(accentColor: "34C759", wideAlignment: "leading", deleteFlickDistance: 48),
        words: [KeyboardBackup.Word]? = nil
    ) -> KeyboardBackup {
        KeyboardBackup(
            kind: kind, version: version, exportedAt: 1_768_003_200, snippets: snippets, settings: settings, userDictionary: words
        )
    }

    private func decode(_ backup: KeyboardBackup) throws -> KeyboardBackup {
        try KeyboardBackup.decode(JSONEncoder().encode(backup))
    }

    func testRoundTripOfCurrentData() throws {
        SnippetStore.save([Snippet(text: "おはよう"), Snippet(text: "1行目\n2行目")])
        KeyboardSettings.accentColor = "FF9500"
        KeyboardSettings.wideAlignment = .trailing
        KeyboardSettings.deleteFlickDistance = 64
        let read = try KeyboardBackup.decode(KeyboardBackup.current().fileData())
        XCTAssertEqual(read.kind, "keyboard")
        XCTAssertEqual(read.snippets, ["おはよう", "1行目\n2行目"])
        XCTAssertEqual(read.settings, .init(accentColor: "FF9500", wideAlignment: "trailing", deleteFlickDistance: 64))
    }

    func testWrongKindIsNotBackup() {
        assertReadError(.notBackup, try decode(backup(kind: "fortuneMeal")))
        assertReadError(.notBackup, try KeyboardBackup.decode(Data("{}".utf8)))
        // When the Gohan Kuji file is chosen by mistake
        let meal = try? FortuneMealBackup.fileData(meals: [Meal(name: "a")], presets: [], sortOrder: nil)
        assertReadError(.notBackup, try KeyboardBackup.decode(meal ?? Data()))
    }

    func testVersion() {
        assertReadError(.notBackup, try decode(backup(version: 0)))
        // The version written is 2 (the version with the user dictionary). Newer versions (3 and above) are not read
        XCTAssertEqual(KeyboardBackup.currentVersion, 2)
        assertReadError(.newerVersion, try decode(backup(version: KeyboardBackup.currentVersion + 1)))
        assertReadError(.newerVersion, try decode(backup(version: 3)))
        assertReadError(.newerVersion, try decode(backup(version: 99)))
        // Versions 1 and 2 can be read. After reading, it becomes the current version
        XCTAssertEqual(try decode(backup(version: 1)).version, KeyboardBackup.currentVersion)
        XCTAssertEqual(try decode(backup(version: 2)).version, KeyboardBackup.currentVersion)
    }

    func testExportedFileUsesCurrentVersion() throws {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: KeyboardBackup.current().fileData()) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 2)
    }

    // MARK: - User dictionary

    /// A version 1 file (no words field)
    private let version1File = """
    {"kind":"keyboard","version":1,"exportedAt":1768003200,"snippets":["おはよう"],
     "settings":{"accentColor":"34C759","wideAlignment":"leading","deleteFlickDistance":48}}
    """

    func testVersion1FileIsReadWithoutWords() throws {
        let read = try KeyboardBackup.decode(Data(version1File.utf8))
        XCTAssertEqual(read.snippets, ["おはよう"])
        XCTAssertNil(read.userDictionary)
        XCTAssertEqual(read.settings, .init(accentColor: "34C759", wideAlignment: "leading", deleteFlickDistance: 48))
        XCTAssertEqual(read.newWordCount(existing: []), 0)
    }

    /// Importing a version 1 file does not erase the current words
    func testApplyingVersion1FileKeepsExistingWords() throws {
        let words = [UserDictionaryEntry(word: "札幌", reading: "さっぽろ")]
        UserDictionaryStore.save(words)
        try KeyboardBackup.decode(Data(version1File.utf8)).apply()
        XCTAssertEqual(UserDictionaryStore.load(), words)
        XCTAssertEqual(SnippetStore.load().map(\.text), ["おはよう"])
    }

    func testWordsRoundTripThroughVersion2File() throws {
        UserDictionaryStore.save([
            UserDictionaryEntry(word: "札幌市東区", reading: "さっぽろしひがしく"),
            UserDictionaryEntry(word: "ラーメン", reading: "らーめん"),
        ])
        let file = try KeyboardBackup.current().fileData()
        let read = try KeyboardBackup.decode(file)
        XCTAssertEqual(read.userDictionary, [
            .init(word: "札幌市東区", reading: "さっぽろしひがしく"), .init(word: "ラーメン", reading: "らーめん"),
        ])
        // IDs are not exported
        let json = try XCTUnwrap(String(data: file, encoding: .utf8))
        XCTAssertFalse(json.contains("\"id\""), "単語に ID を入れない")
        // Import into another device (an empty state)
        UserDictionaryStore.save([])
        XCTAssertEqual(read.newWordCount(existing: []), 2)
        read.apply()
        let loaded = UserDictionaryStore.load()
        XCTAssertEqual(loaded.map(\.word), ["札幌市東区", "ラーメン"])
        XCTAssertEqual(loaded.map(\.reading), ["さっぽろしひがしく", "らーめん"])
    }

    func testApplyAddsOnlyNewWordsAndKeepsExistingOnes() throws {
        let existing = UserDictionaryEntry(word: "札幌", reading: "さっぽろ")
        UserDictionaryStore.save([existing])
        let read = try decode(backup(version: 2, words: [.init(word: "札幌", reading: "さっぽろ"), .init(word: "函館", reading: "はこだて")]))
        XCTAssertEqual(read.newWordCount(existing: UserDictionaryStore.load()), 1)
        read.apply()
        XCTAssertEqual(UserDictionaryStore.load().map(\.word), ["札幌", "函館"])
        XCTAssertEqual(UserDictionaryStore.load().first, existing)
        // Importing twice does not add more
        read.apply()
        XCTAssertEqual(UserDictionaryStore.load().map(\.word), ["札幌", "函館"])
        XCTAssertEqual(read.newWordCount(existing: UserDictionaryStore.load()), 0)
    }

    func testEmptyWordListInVersion2FileKeepsExistingWords() throws {
        UserDictionaryStore.save([UserDictionaryEntry(word: "札幌", reading: "さっぽろ")])
        try decode(backup(version: 2, words: [])).apply()
        XCTAssertEqual(UserDictionaryStore.load().map(\.word), ["札幌"])
    }

    func testBadWordsInFileAreDropped() throws {
        let read = try decode(backup(version: 2, words: [
            .init(word: "良い", reading: "よい"),
            .init(word: "", reading: "あ"),
            .init(word: "英字", reading: "abc"),
            .init(word: "良い", reading: "よい"),
            .init(word: "ラーメン", reading: "ラーメン"),
            .init(word: "改行\nあり", reading: "あ"),
        ]))
        XCTAssertEqual(read.userDictionary, [.init(word: "良い", reading: "よい"), .init(word: "ラーメン", reading: "らーめん")])
    }

    func testTooManyWordsIsNotBackup() throws {
        let words = (0...UserDictionary.maxEntries).map { KeyboardBackup.Word(word: "w\($0)", reading: "あ") }
        assertReadError(.notBackup, try decode(backup(version: 2, words: words)), "単語が多すぎる")
        XCTAssertEqual(
            try decode(backup(version: 2, words: Array(words.dropLast()))).userDictionary?.count, UserDictionary.maxEntries
        )
    }

    func testNewerVersionWithWordsIsRejected() {
        assertReadError(.newerVersion, try decode(backup(version: 3, words: [.init(word: "札幌", reading: "さっぽろ")])))
    }

    func testLimits() throws {
        let many = (0...KeyboardBackup.maxSnippets).map { "\($0)" }
        assertReadError(.notBackup, try decode(backup(snippets: many)), "定型文が多すぎる")
        let long = String(repeating: "x", count: KeyboardBackup.maxSnippetLength + 1)
        assertReadError(.notBackup, try decode(backup(snippets: [long])), "定型文が長すぎる")
        XCTAssertEqual(try decode(backup(snippets: Array(many.dropLast()))).snippets.count, KeyboardBackup.maxSnippets)
        XCTAssertNoThrow(try decode(backup(snippets: [String(long.dropLast())])))
    }

    func testInvalidSettingValuesAreDropped() throws {
        let read = try decode(backup(settings: .init(accentColor: "123456", wideAlignment: "diagonal", deleteFlickDistance: 17)))
        XCTAssertEqual(read.settings, .init(accentColor: nil, wideAlignment: nil, deleteFlickDistance: nil))
        let valid = try decode(backup())
        XCTAssertEqual(valid.settings, .init(accentColor: "34C759", wideAlignment: "leading", deleteFlickDistance: 48))
    }

    func testEmptySnippetsAreDropped() throws {
        XCTAssertEqual(try decode(backup(snippets: ["", "a", "", "b"])).snippets, ["a", "b"])
    }

    func testMergeKeepsExistingOrderAndAddsOnlyNewSnippets() {
        let existing = [Snippet(text: "a"), Snippet(text: "b")]
        let incoming = backup(snippets: ["b", "c", "c", "d"])
        let merged = incoming.mergedSnippets(into: existing)
        XCTAssertEqual(merged.map(\.text), ["a", "b", "c", "d"])
        // The current snippets keep their IDs as they are
        XCTAssertEqual(Array(merged.prefix(2)), existing)
        XCTAssertEqual(incoming.newSnippetCount(existing: existing), 2)
        XCTAssertEqual(backup(snippets: ["a"]).newSnippetCount(existing: existing), 0)
    }

    func testApplyAddsSnippetsAndReplacesSettings() throws {
        SnippetStore.save([Snippet(text: "a")])
        try decode(backup(snippets: ["a", "b"])).apply()
        XCTAssertEqual(SnippetStore.load().map(\.text), ["a", "b"])
        XCTAssertEqual(KeyboardSettings.accentColor, "34C759")
        XCTAssertEqual(KeyboardSettings.wideAlignment, .leading)
        XCTAssertEqual(KeyboardSettings.deleteFlickDistance, 48)
    }

    /// Settings that were not imported (because the values were abnormal) stay as the current settings
    func testApplyKeepsCurrentSettingsForDroppedValues() throws {
        KeyboardSettings.accentColor = "FF9500"
        KeyboardSettings.wideAlignment = .trailing
        KeyboardSettings.deleteFlickDistance = 64
        try decode(backup(snippets: [], settings: .init(accentColor: "zz", wideAlignment: nil, deleteFlickDistance: 1))).apply()
        XCTAssertEqual(KeyboardSettings.accentColor, "FF9500")
        XCTAssertEqual(KeyboardSettings.wideAlignment, .trailing)
        XCTAssertEqual(KeyboardSettings.deleteFlickDistance, 64)
        XCTAssertEqual(SnippetStore.load(), [])
    }
}

final class BackupFileTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(size: Int) throws -> URL {
        let url = directory.appending(path: "\(size).json")
        try Data(repeating: 0x20, count: size).write(to: url)
        return url
    }

    func testReadSizeLimit() throws {
        XCTAssertEqual(try BackupFile.read(file(size: 100), maxSize: 100).count, 100)
        XCTAssertEqual(try BackupFile.read(file(size: 0), maxSize: 100).count, 0)
        assertReadError(.tooLarge, try BackupFile.read(file(size: 101), maxSize: 100))
    }

    func testMissingFileThrows() {
        XCTAssertThrowsError(try BackupFile.read(directory.appending(path: "none.json"), maxSize: 100))
    }

    func testFilename() {
        let date = Date(timeIntervalSince1970: 1_764_547_200) // 2025-12-01 UTC
        XCTAssertTrue(BackupFile.filename("keyboard", date: date).hasPrefix("capsulets-keyboard-2025-1"))
        XCTAssertTrue(BackupFile.filename("keyboard", date: date).hasSuffix(".json"))
    }
}
