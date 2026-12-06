import XCTest
@testable import AppTestHost

/// The rules of the clip notebook (pure logic on arrays)
final class ClipLogicTests: XCTestCase {
    /// Increasing dates: a larger index is newer
    private func date(_ index: Int) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + Double(index)) }

    private func texts(_ clips: [Clip]) -> [String] { clips.map(\.text) }

    func testAddKeepsNewestFirst() {
        var clips: [Clip] = []
        clips = ClipLogic.add("a", to: clips, now: date(1))
        clips = ClipLogic.add("b", to: clips, now: date(2))
        clips = ClipLogic.add("c", to: clips, now: date(3))
        XCTAssertEqual(texts(ClipLogic.unpinned(clips)), ["c", "b", "a"])
        XCTAssertEqual(clips.first { $0.text == "b" }?.createdAt, date(2))
        XCTAssertFalse(clips.contains(where: \.pinned))
    }

    func testAddTrimsAndIgnoresBlank() {
        var clips = ClipLogic.add("  hello \n", to: [], now: date(1))
        XCTAssertEqual(texts(clips), ["hello"])
        clips = ClipLogic.add("   \n\t", to: clips, now: date(2))
        clips = ClipLogic.add("", to: clips, now: date(3))
        XCTAssertEqual(texts(clips), ["hello"])
        XCTAssertNil(ClipLogic.normalized(" \n "))
    }

    func testVeryLongTextIsCut() throws {
        let long = String(repeating: "あ", count: ClipLogic.maxTextLength + 10)
        let clips = ClipLogic.add(long, to: [], now: date(1))
        XCTAssertEqual(try XCTUnwrap(clips.first).text.count, ClipLogic.maxTextLength)
    }

    func testSameTextMovesToTopInsteadOfDuplicating() {
        var clips: [Clip] = []
        clips = ClipLogic.add("a", to: clips, now: date(1))
        clips = ClipLogic.add("b", to: clips, now: date(2))
        let idOfA = clips.first { $0.text == "a" }?.id
        clips = ClipLogic.add("a", to: clips, now: date(3))
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(texts(ClipLogic.unpinned(clips)), ["a", "b"])
        XCTAssertEqual(clips.first { $0.text == "a" }?.id, idOfA, "the same clip moves, not a new one")
        XCTAssertEqual(clips.first { $0.text == "a" }?.createdAt, date(3))
        // Whitespace around the text does not make it a different clip
        clips = ClipLogic.add(" b\n", to: clips, now: date(4))
        XCTAssertEqual(texts(ClipLogic.unpinned(clips)), ["b", "a"])
    }

    func testSameTextAsPinnedClipAddsNothing() {
        var clips = ClipLogic.add("a", to: [], now: date(1))
        clips = ClipLogic.setPinned(true, id: clips[0].id, in: clips)
        let after = ClipLogic.add("a", to: clips, now: date(2))
        XCTAssertEqual(after, clips)
    }

    func testPinAndUnpin() {
        var clips: [Clip] = []
        for (i, text) in ["a", "b", "c"].enumerated() { clips = ClipLogic.add(text, to: clips, now: date(i)) }
        let a = clips.first { $0.text == "a" }!
        clips = ClipLogic.setPinned(true, id: a.id, in: clips)
        XCTAssertEqual(texts(ClipLogic.pinned(clips)), ["a"])
        XCTAssertEqual(texts(ClipLogic.unpinned(clips)), ["c", "b"])
        clips = ClipLogic.setPinned(false, id: a.id, in: clips)
        XCTAssertTrue(ClipLogic.pinned(clips).isEmpty)
        // Unpinning keeps the original date, so it goes back to its old place
        XCTAssertEqual(texts(ClipLogic.unpinned(clips)), ["c", "b", "a"])
        // An unknown ID changes nothing
        XCTAssertEqual(ClipLogic.setPinned(true, id: UUID(), in: clips), clips)
    }

    func testDelete() {
        var clips: [Clip] = []
        for (i, text) in ["a", "b"].enumerated() { clips = ClipLogic.add(text, to: clips, now: date(i)) }
        let a = clips.first { $0.text == "a" }!
        clips = ClipLogic.delete(id: a.id, in: clips)
        XCTAssertEqual(texts(clips), ["b"])
        XCTAssertEqual(ClipLogic.delete(id: UUID(), in: clips), clips)
    }

    func testCapDropsOldestUnpinnedAndKeepsPinned() {
        var clips: [Clip] = []
        // Three pinned clips that are older than everything else
        for i in 0..<3 {
            clips = ClipLogic.add("p\(i)", to: clips, now: date(i))
            clips = ClipLogic.setPinned(true, id: clips.first { $0.text == "p\(i)" }!.id, in: clips)
        }
        for i in 0..<(ClipLogic.maxUnpinned + 5) {
            clips = ClipLogic.add("c\(i)", to: clips, now: date(10 + i))
        }
        let unpinned = ClipLogic.unpinned(clips)
        XCTAssertEqual(unpinned.count, ClipLogic.maxUnpinned)
        XCTAssertEqual(unpinned.first?.text, "c\(ClipLogic.maxUnpinned + 4)")
        XCTAssertEqual(unpinned.last?.text, "c5", "the 5 oldest are dropped")
        XCTAssertEqual(Set(texts(ClipLogic.pinned(clips))), ["p0", "p1", "p2"])
    }

    func testUnpinningOverTheLimitDropsTheOldest() {
        var clips = ClipLogic.add("old pinned", to: [], now: date(0))
        clips = ClipLogic.setPinned(true, id: clips[0].id, in: clips)
        for i in 0..<ClipLogic.maxUnpinned {
            clips = ClipLogic.add("c\(i)", to: clips, now: date(1 + i))
        }
        XCTAssertEqual(clips.count, ClipLogic.maxUnpinned + 1)
        clips = ClipLogic.setPinned(false, id: clips.first { $0.text == "old pinned" }!.id, in: clips)
        XCTAssertEqual(clips.count, ClipLogic.maxUnpinned)
        XCTAssertFalse(texts(clips).contains("old pinned"))
    }

    func testSearchIsCaseInsensitiveContains() {
        var clips: [Clip] = []
        for (i, text) in ["Hello World", "hello again", "Swift"].enumerated() { clips = ClipLogic.add(text, to: clips, now: date(i)) }
        XCTAssertEqual(Set(texts(ClipLogic.search(clips, query: "HELLO"))), ["Hello World", "hello again"])
        XCTAssertEqual(texts(ClipLogic.search(clips, query: "wor")), ["Hello World"])
        XCTAssertTrue(ClipLogic.search(clips, query: "zzz").isEmpty)
        XCTAssertEqual(ClipLogic.search(clips, query: "  ").count, 3, "a blank query keeps everything")
    }

    func testLatestConsidersPinnedClipsToo() {
        var clips: [Clip] = []
        XCTAssertNil(ClipLogic.latest(clips))
        for (i, text) in ["a", "b"].enumerated() { clips = ClipLogic.add(text, to: clips, now: date(i)) }
        clips = ClipLogic.setPinned(true, id: clips.first { $0.text == "b" }!.id, in: clips)
        XCTAssertEqual(ClipLogic.latest(clips)?.text, "b")
    }
}

/// Saving and loading, the Shortcuts logic, and backup
final class ClipsStoreTests: XCTestCase {
    private func date(_ index: Int) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + Double(index)) }

    private func clearClips() {
        let defaults = AppGroup.defaults
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("clips.") {
            defaults.removeObject(forKey: key)
        }
    }

    override func setUp() { clearClips() }
    override func tearDown() { clearClips() }

    func testEmptyWhenNothingSaved() {
        XCTAssertEqual(ClipsStore.load(), [])
    }

    func testPersistenceRoundTrip() {
        ClipsStore.add("a", now: date(1))
        ClipsStore.add("b", now: date(2))
        let b = ClipsStore.load().first { $0.text == "b" }!
        ClipsStore.setPinned(true, id: b.id)
        let loaded = ClipsStore.load()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded.first { $0.text == "b" }, Clip(id: b.id, text: "b", createdAt: date(2), pinned: true))
        XCTAssertEqual(loaded.first { $0.text == "a" }?.createdAt, date(1))
    }

    func testStoreDedupeAndDelete() {
        ClipsStore.add("a", now: date(1))
        ClipsStore.add("b", now: date(2))
        ClipsStore.add("a", now: date(3))
        XCTAssertEqual(ClipLogic.unpinned(ClipsStore.load()).map(\.text), ["a", "b"])
        let a = ClipsStore.load().first { $0.text == "a" }!
        ClipsStore.delete(id: a.id)
        XCTAssertEqual(ClipsStore.load().map(\.text), ["b"])
    }

    func testSaveIntentSavesThroughTheSameRules() throws {
        try ClipsStore.saveFromIntent("  from shortcuts \n", now: date(1))
        try ClipsStore.saveFromIntent("other", now: date(2))
        try ClipsStore.saveFromIntent("from shortcuts", now: date(3))
        XCTAssertEqual(ClipLogic.unpinned(ClipsStore.load()).map(\.text), ["from shortcuts", "other"])
    }

    func testSaveIntentRejectsBlankText() {
        for blank in ["", "   ", "\n\t "] {
            XCTAssertThrowsError(try ClipsStore.saveFromIntent(blank)) { error in
                XCTAssertEqual(error as? ClipsError, .emptyText)
            }
        }
        XCTAssertEqual(ClipsStore.load(), [])
    }

    func testGetLatestIntentReturnsNewestByDateAndFailsWhenEmpty() throws {
        XCTAssertThrowsError(try ClipsStore.latestTextForIntent()) { error in
            XCTAssertEqual(error as? ClipsError, .noClips)
        }
        try ClipsStore.saveFromIntent("first", now: date(1))
        try ClipsStore.saveFromIntent("second", now: date(2))
        XCTAssertEqual(try ClipsStore.latestTextForIntent(), "second")
        // A pinned clip counts too, by its date
        let first = ClipsStore.load().first { $0.text == "first" }!
        ClipsStore.setPinned(true, id: first.id)
        XCTAssertEqual(try ClipsStore.latestTextForIntent(), "second")
        try ClipsStore.saveFromIntent("second", now: date(5))
        try ClipsStore.saveFromIntent("third", now: date(6))
        XCTAssertEqual(try ClipsStore.latestTextForIntent(), "third")
    }

    func testErrorsHaveUserFacingMessages() {
        XCTAssertFalse(ClipsError.emptyText.localizedDescription.isEmpty)
        XCTAssertNotEqual(ClipsError.emptyText.localizedDescription, ClipsError.noClips.localizedDescription)
    }

    func testBackupRoundTrip() throws {
        let clips = [Clip(text: "a", createdAt: date(1)), Clip(text: "b", createdAt: date(2), pinned: true)]
        let read = try ClipsBackup.decode(ClipsBackup.fileData(clips: clips))
        XCTAssertEqual(read.clips, clips)
        XCTAssertEqual(read.version, ClipsBackup.currentVersion)
        XCTAssertEqual(ClipsBackup.summary(read), "クリップ2件")
    }

    func testBackupRejectsBadFiles() throws {
        assertReadError(.notBackup, try ClipsBackup.decode(Data("not json".utf8)))
        assertReadError(.notBackup, try ClipsBackup.decode(Data("{}".utf8)))
        let encoder = JSONEncoder()
        let newer = try encoder.encode(ClipsStore.Export(version: 2, clips: []))
        assertReadError(.newerVersion, try ClipsBackup.decode(newer))
        let blank = try encoder.encode(ClipsStore.Export(version: 1, clips: [Clip(text: "  ", createdAt: date(1))]))
        assertReadError(.notBackup, try ClipsBackup.decode(blank), "blank text")
        let same = Clip(text: "a", createdAt: date(1))
        let duplicated = try encoder.encode(ClipsStore.Export(version: 1, clips: [same, same]))
        assertReadError(.notBackup, try ClipsBackup.decode(duplicated), "duplicate IDs")
    }

    func testImporterReplacesTheClips() throws {
        ClipsStore.add("before", now: date(1))
        let export = ClipsStore.Export(version: 1, clips: [Clip(text: "x", createdAt: date(1)), Clip(text: "y", createdAt: date(2))])
        let data = try JSONEncoder().encode(export)
        let importer = try XCTUnwrap(CapsuletRegistry.capsulet(id: "clips")?.importer)
        XCTAssertEqual(try importer.describe(data), "クリップ2件")
        try importer.apply(data)
        XCTAssertEqual(Set(ClipsStore.load().map(\.text)), ["x", "y"])
        XCTAssertThrowsError(try importer.describe(Data("{}".utf8)))
    }

    func testClipsCapsuletIsRegistered() throws {
        let clips = try XCTUnwrap(CapsuletRegistry.capsulet(id: "clips"))
        XCTAssertEqual(clips.title, "クリップ帳")
        XCTAssertEqual(clips.systemImage, "doc.on.clipboard")
        XCTAssertEqual(CapsuletRegistry.all.map(\.id), ["fortuneMeal", "clips"], "after Gohan Kuji")
    }
}

/// Reading what the paste button or the share sheet hands over
final class ClipsItemProvidersTests: XCTestCase {
    func testPlainTextIsRead() async {
        let text = await ClipsItemProviders.text(from: [NSItemProvider(object: "hello" as NSString)])
        XCTAssertEqual(text, "hello")
    }

    func testWebURLIsReadAsItsString() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/a?b=c"))
        let text = await ClipsItemProviders.text(from: [NSItemProvider(object: url as NSURL)])
        XCTAssertEqual(text, "https://example.com/a?b=c")
    }

    func testFileURLIsIgnored() async {
        let text = await ClipsItemProviders.text(from: [NSItemProvider(object: URL(fileURLWithPath: "/tmp/x.txt") as NSURL)])
        XCTAssertNil(text)
    }

    func testFirstReadableProviderWins() async throws {
        let url = try XCTUnwrap(URL(string: "https://example.com"))
        let text = await ClipsItemProviders.text(from: [NSItemProvider(object: url as NSURL), NSItemProvider(object: "memo" as NSString)])
        // Providers are read in order; the first readable one wins
        XCTAssertEqual(text, "https://example.com")
    }

    func testNothingReadable() async {
        let text = await ClipsItemProviders.text(from: [])
        XCTAssertNil(text)
    }
}
