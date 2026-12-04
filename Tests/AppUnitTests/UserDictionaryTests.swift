import XCTest
@testable import AppTestHost

/// ユーザー辞書の読み・単語の確かめ方
final class UserDictionaryValidationTests: XCTestCase {
    private func validate(
        _ word: String, _ reading: String, existing: [UserDictionaryEntry] = [], editingID: UUID? = nil
    ) -> Result<UserDictionaryEntry, UserDictionary.ValidationError> {
        UserDictionary.validate(word: word, reading: reading, existing: existing, editingID: editingID)
    }

    private func assertFails(
        _ error: UserDictionary.ValidationError, _ word: String, _ reading: String, _ message: String = "",
        existing: [UserDictionaryEntry] = [], editingID: UUID? = nil,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        switch validate(word, reading, existing: existing, editingID: editingID) {
        case .success(let entry):
            XCTFail("通ってはいけない: \(word) / \(reading) → \(entry) \(message)", file: file, line: line)
        case .failure(let actual):
            XCTAssertEqual(actual, error, "\(word) / \(reading) \(message)", file: file, line: line)
        }
    }

    private func assertPasses(
        _ word: String, _ reading: String, word expectedWord: String? = nil, reading expectedReading: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        switch validate(word, reading) {
        case .success(let entry):
            XCTAssertEqual(entry.word, expectedWord ?? word, file: file, line: line)
            XCTAssertEqual(entry.reading, expectedReading, file: file, line: line)
        case .failure(let error):
            XCTFail("通るはず: \(word) / \(reading) → \(error)", file: file, line: line)
        }
    }

    // MARK: - 読み

    func testHiraganaReadingPasses() {
        assertPasses("札幌市東区", "さっぽろしひがしく", reading: "さっぽろしひがしく")
        assertPasses("ゔ", "ゔ", reading: "ゔ")
        // ひらがなの範囲の端（ぁ と ゖ）
        assertPasses("a", "ぁ", reading: "ぁ")
    }

    func testKatakanaReadingIsConvertedToHiragana() {
        assertPasses("札幌", "サッポロ", reading: "さっぽろ")
        assertPasses("ゔぁ", "ヴァ", reading: "ゔぁ")
        // ひらがなとカタカナが混ざっていても、全部ひらがなになる
        assertPasses("x", "さッぽロ", reading: "さっぽろ")
        XCTAssertEqual(UserDictionary.normalizedReading("ァヶ"), "ぁゖ")
    }

    func testHalfWidthKatakanaIsConvertedToHiragana() {
        assertPasses("札幌", "ｻｯﾎﾟﾛ", reading: "さっぽろ")
        // 濁点つきの半角カナも 1 文字になる
        XCTAssertEqual(UserDictionary.normalizedReading("ﾊﾞ"), "ば")
    }

    func testProlongedSoundMarkIsAllowed() {
        assertPasses("ラーメン", "らーめん", reading: "らーめん")
        assertPasses("ラーメン", "ラーメン", reading: "らーめん")
        // 半角の長音（ｰ）は全角の「ー」になる
        assertPasses("ラーメン", "ﾗｰﾒﾝ", reading: "らーめん")
        // 「ー」だけでもよみとしては通る（決まりに反しない）
        assertPasses("伸ばす", "ー", reading: "ー")
    }

    func testReadingWithOtherCharactersIsRejected() {
        let rejected = [
            "abc", "ABC", "かなabc", "123", "１２３", "漢字", "かん字", "かな!", "かな、", "かな。", "か・な",
            "かな　まる", "かな まる", "か\nな", "か\tな", "😀", "ヷ", "〜", "～", "-", "ｰ-",
        ]
        for reading in rejected {
            assertFails(.readingCharacters, "単語", reading, "（読み: \(reading.debugDescription)）")
        }
    }

    func testEmptyReadingIsRejected() {
        assertFails(.emptyReading, "単語", "")
        assertFails(.emptyReading, "単語", "   ")
        assertFails(.emptyReading, "単語", " \n\t　")
    }

    func testSurroundingWhitespaceIsTrimmed() {
        assertPasses("  札幌  ", "  さっぽろ  ", word: "札幌", reading: "さっぽろ")
        assertPasses("\n札幌\n", "\tさっぽろ\n", word: "札幌", reading: "さっぽろ")
        // 全角の空白も取る
        assertPasses("　札幌　", "　さっぽろ　", word: "札幌", reading: "さっぽろ")
        XCTAssertEqual(UserDictionary.normalizedWord(" a b "), "a b", "間の空白は残す")
    }

    func testReadingLengthLimit() {
        let fits = String(repeating: "あ", count: UserDictionary.maxReadingLength)
        assertPasses("x", fits, reading: fits)
        assertFails(.readingTooLong, "x", fits + "あ")
        // カタカナは直したあとの長さで見る
        assertFails(.readingTooLong, "x", String(repeating: "ア", count: UserDictionary.maxReadingLength + 1))
    }

    // MARK: - 単語

    func testEmptyWordIsRejected() {
        assertFails(.emptyWord, "", "あ")
        assertFails(.emptyWord, "  \n ", "あ")
        // 単語もよみも空なら、先に単語を言う
        assertFails(.emptyWord, "", "")
    }

    func testWordLengthLimit() {
        let fits = String(repeating: "字", count: UserDictionary.maxWordLength)
        assertPasses(fits, "あ", reading: "あ")
        assertFails(.wordTooLong, fits + "字", "あ")
    }

    func testWordWithLineBreakOrTabIsRejected() {
        assertFails(.wordHasLineBreak, "札幌\n東区", "あ")
        assertFails(.wordHasLineBreak, "札幌\r\n東区", "あ")
        assertFails(.wordHasLineBreak, "札幌\t東区", "あ")
        // 前後の改行は取るだけ
        assertPasses("札幌\n", "あ", word: "札幌", reading: "あ")
    }

    func testWordMayContainAnyOtherCharacters() {
        assertPasses("Hello, 世界! 😀", "はろー", word: "Hello, 世界! 😀", reading: "はろー")
    }

    // MARK: - 重複・数

    func testDuplicateIsRejected() {
        let existing = [UserDictionaryEntry(word: "札幌", reading: "さっぽろ")]
        assertFails(.duplicate, "札幌", "さっぽろ", existing: existing)
        // 整えたあとで同じなら重複
        assertFails(.duplicate, " 札幌 ", "サッポロ", existing: existing)
        // 表記かよみのどちらかが違えば別の単語
        XCTAssertNoThrow(try validate("札幌", "さつほろ").get(), "空の一覧")
        if case .failure(let error) = validate("札幌市", "さっぽろ", existing: existing) { XCTFail("\(error)") }
        if case .failure(let error) = validate("札幌", "さっぽろし", existing: existing) { XCTFail("\(error)") }
    }

    func testEditingDoesNotCountItselfAsDuplicate() throws {
        let a = UserDictionaryEntry(word: "札幌", reading: "さっぽろ")
        let b = UserDictionaryEntry(word: "函館", reading: "はこだて")
        // 自分と同じ内容のまま保存できる。ID は変わらない
        let same = try validate("札幌", "さっぽろ", existing: [a, b], editingID: a.id).get()
        XCTAssertEqual(same.id, a.id)
        // 読みだけ直す
        let changed = validate("札幌", "サッポロ市", existing: [a, b], editingID: a.id)
        if case .success = changed { XCTFail("「市」は漢字なので通らない") }
        let fixed = try validate("札幌", "さっぽろし", existing: [a, b], editingID: a.id).get()
        XCTAssertEqual(fixed.id, a.id)
        XCTAssertEqual(fixed.reading, "さっぽろし")
        // ほかの語と同じ内容にはできない
        assertFails(.duplicate, "函館", "はこだて", existing: [a, b], editingID: a.id)
    }

    func testNewEntryGetsNewID() throws {
        let a = UserDictionaryEntry(word: "札幌", reading: "さっぽろ")
        let added = try validate("函館", "はこだて", existing: [a]).get()
        XCTAssertNotEqual(added.id, a.id)
    }

    func testLimitOnNumberOfEntries() throws {
        let full = (0..<UserDictionary.maxEntries).map { UserDictionaryEntry(word: "w\($0)", reading: "あ") }
        assertFails(.tooMany, "新しい", "あ", existing: full)
        // 1 語足りないなら足せる
        XCTAssertNoThrow(try validate("新しい", "あ", existing: Array(full.dropLast())).get())
        // いっぱいでも、今ある語の編集はできる
        XCTAssertNoThrow(try validate("直した", "あ", existing: full, editingID: full[0].id).get())
    }

    func testErrorMessagesAreReadable() {
        let errors: [UserDictionary.ValidationError] = [
            .emptyWord, .emptyReading, .wordTooLong, .readingTooLong, .wordHasLineBreak, .readingCharacters, .duplicate, .tooMany,
        ]
        for error in errors {
            XCTAssertFalse(error.errorDescription?.isEmpty ?? true, "\(error)")
        }
        XCTAssertTrue(UserDictionary.ValidationError.readingCharacters.errorDescription?.contains("ひらがな") ?? false)
    }

    func testReadingCharacterRange() {
        for scalar in "あいうんぁゔー".unicodeScalars {
            XCTAssertTrue(UserDictionary.isReadingCharacter(scalar), "\(scalar)")
        }
        for scalar in "アa1 、。・ｰ漢".unicodeScalars {
            XCTAssertFalse(UserDictionary.isReadingCharacter(scalar), "\(scalar)")
        }
    }
}

/// ユーザー辞書の保存と読み込み
final class UserDictionaryStoreTests: XCTestCase {
    override func setUp() {
        UserDictionaryStore.save([])
    }

    override func tearDown() {
        AppGroup.defaults.removeObject(forKey: "keyboard.userDictionary")
    }

    func testNothingSavedLoadsAsEmpty() {
        AppGroup.defaults.removeObject(forKey: "keyboard.userDictionary")
        XCTAssertEqual(UserDictionaryStore.load(), [])
    }

    func testSaveAndLoadRoundTrip() {
        let entries = [
            UserDictionaryEntry(word: "札幌市東区", reading: "さっぽろしひがしく"),
            UserDictionaryEntry(word: "ラーメン", reading: "らーめん"),
            UserDictionaryEntry(word: "Hello, 世界", reading: "はろー"),
        ]
        UserDictionaryStore.save(entries)
        // ID も、並びも、そのまま戻る
        XCTAssertEqual(UserDictionaryStore.load(), entries)
        XCTAssertEqual(UserDictionaryStore.load().map(\.id), entries.map(\.id))
    }

    func testSaveReplacesAndDeleteIsSaved() {
        let a = UserDictionaryEntry(word: "a", reading: "あ")
        let b = UserDictionaryEntry(word: "b", reading: "び")
        UserDictionaryStore.save([a, b])
        UserDictionaryStore.save([b])
        XCTAssertEqual(UserDictionaryStore.load(), [b])
        UserDictionaryStore.save([])
        XCTAssertEqual(UserDictionaryStore.load(), [])
    }

    func testEditedEntryKeepsItsIDAndPosition() throws {
        let a = UserDictionaryEntry(word: "a", reading: "あ")
        let b = UserDictionaryEntry(word: "b", reading: "び")
        UserDictionaryStore.save([a, b])
        var entries = UserDictionaryStore.load()
        entries[0] = try UserDictionary.validate(word: "a2", reading: "あー", existing: entries, editingID: a.id).get()
        UserDictionaryStore.save(entries)
        let loaded = UserDictionaryStore.load()
        XCTAssertEqual(loaded.map(\.id), [a.id, b.id])
        XCTAssertEqual(loaded.map(\.word), ["a2", "b"])
        XCTAssertEqual(loaded.map(\.reading), ["あー", "び"])
    }

    func testBrokenDataLoadsAsEmpty() {
        for text in ["", "not json", "{}", "[]", "{\"version\":1}", "{\"version\":1,\"entries\":3}"] {
            XCTAssertEqual(UserDictionary.decode(Data(text.utf8)), [], text)
        }
    }

    func testUnreadableEntriesAreSkippedButOthersAreRead() {
        let id = UUID().uuidString
        let json = """
        {"version":1,"entries":[
          {"id":"\(id)","word":"札幌","reading":"さっぽろ"},
          {"word":"IDなし","reading":"あ"},
          {"id":"\(UUID().uuidString)","word":1,"reading":"あ"},
          "文字列",
          null
        ]}
        """
        let loaded = UserDictionary.decode(Data(json.utf8))
        XCTAssertEqual(loaded.map(\.word), ["札幌"])
        XCTAssertEqual(loaded.first?.id.uuidString, id)
    }

    func testDecodeDropsEntriesThatBreakTheRules() {
        let entries = [
            UserDictionaryEntry(word: "良い", reading: "よい"),
            UserDictionaryEntry(word: "", reading: "あ"),
            UserDictionaryEntry(word: "よみが英字", reading: "abc"),
            UserDictionaryEntry(word: "よみが空", reading: " "),
            UserDictionaryEntry(word: "改行\nあり", reading: "あ"),
            // 保存のあとでカタカナの読みが入っていても、ひらがなに直して読む
            UserDictionaryEntry(word: "ラーメン", reading: "ラーメン"),
            // 直したあとで同じになるものは重複
            UserDictionaryEntry(word: "ラーメン", reading: "らーめん"),
            UserDictionaryEntry(word: "良い", reading: "よい"),
        ]
        UserDictionaryStore.save(entries)
        let loaded = UserDictionaryStore.load()
        XCTAssertEqual(loaded.map(\.word), ["良い", "ラーメン"])
        XCTAssertEqual(loaded.map(\.reading), ["よい", "らーめん"])
    }

    func testDuplicateIDsAreReissued() {
        let id = UUID()
        let entries = [
            UserDictionaryEntry(id: id, word: "a", reading: "あ"),
            UserDictionaryEntry(id: id, word: "b", reading: "び"),
        ]
        let loaded = UserDictionary.sanitized(entries)
        XCTAssertEqual(loaded.map(\.word), ["a", "b"])
        XCTAssertEqual(Set(loaded.map(\.id)).count, 2)
        XCTAssertEqual(loaded[0].id, id)
    }

    func testDecodeStopsAtMaxEntries() {
        let many = (0..<(UserDictionary.maxEntries + 5)).map { UserDictionaryEntry(word: "w\($0)", reading: "あ") }
        let loaded = UserDictionary.sanitized(many)
        XCTAssertEqual(loaded.count, UserDictionary.maxEntries)
        XCTAssertEqual(loaded.last?.word, "w\(UserDictionary.maxEntries - 1)")
    }

    func testEncodedFileHasVersion() throws {
        let data = try XCTUnwrap(UserDictionary.encode([UserDictionaryEntry(word: "a", reading: "あ")]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, UserDictionary.currentVersion)
        XCTAssertEqual((object["entries"] as? [Any])?.count, 1)
    }

    func testMergeAddsOnlyNewWords() {
        let a = UserDictionaryEntry(word: "札幌", reading: "さっぽろ")
        let incoming = [
            UserDictionaryEntry(word: "札幌", reading: "さっぽろ"),
            UserDictionaryEntry(word: "函館", reading: "はこだて"),
            UserDictionaryEntry(word: "函館", reading: "はこだて"),
            UserDictionaryEntry(word: "悪い", reading: "abc"),
        ]
        let merged = UserDictionary.merged(incoming, into: [a])
        XCTAssertEqual(merged.added, 1)
        XCTAssertEqual(merged.entries.map(\.word), ["札幌", "函館"])
        XCTAssertEqual(merged.entries[0], a, "今の単語は変えない")
        XCTAssertNotEqual(merged.entries[1].id, incoming[1].id, "ID は付け直す")
    }

    func testMergeStopsAtLimit() {
        let existing = (0..<(UserDictionary.maxEntries - 1)).map { UserDictionaryEntry(word: "w\($0)", reading: "あ") }
        let incoming = [UserDictionaryEntry(word: "x", reading: "あ"), UserDictionaryEntry(word: "y", reading: "あ")]
        let merged = UserDictionary.merged(incoming, into: existing)
        XCTAssertEqual(merged.added, 1)
        XCTAssertEqual(merged.entries.count, UserDictionary.maxEntries)
    }

    func testConverterEntriesUseKatakanaReading() {
        let entries = [
            UserDictionaryEntry(word: "札幌", reading: "さっぽろ"),
            UserDictionaryEntry(word: "ラーメン", reading: "らーめん"),
            UserDictionaryEntry(word: "ヴァイオリン", reading: "ゔぁいおりん"),
            UserDictionaryEntry(word: "小さい", reading: "ぁゖ"),
        ]
        let converted = UserDictionary.converterEntries(entries)
        XCTAssertEqual(converted.map(\.word), ["札幌", "ラーメン", "ヴァイオリン", "小さい"])
        XCTAssertEqual(converted.map(\.katakanaReading), ["サッポロ", "ラーメン", "ヴァイオリン", "ァヶ"])
    }
}
