import XCTest
@testable import AppTestHost

/// The procedure for clearing conversion learning (the app writes a marker, and the keyboard clears the next time it appears)
final class LearningResetTests: XCTestCase {
    private let requestedKey = "keyboard.learningResetRequestedAt"
    private let doneKey = "keyboard.learningResetDoneAt"
    private var directory: URL!

    override func setUpWithError() throws {
        clearMarks()
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("LearningResetTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() {
        clearMarks()
        UserDictionaryStore.save([])
        try? FileManager.default.removeItem(at: directory)
    }

    private func clearMarks() {
        AppGroup.defaults.removeObject(forKey: requestedKey)
        AppGroup.defaults.removeObject(forKey: doneKey)
    }

    // MARK: - Deciding whether to clear

    func testNoRequestMeansNoReset() {
        XCTAssertFalse(LearningReset.shouldReset(requested: nil, handled: nil, isComposing: false))
        XCTAssertFalse(LearningReset.shouldReset(requested: nil, handled: 100, isComposing: false))
    }

    func testRequestNotHandledYetMeansReset() {
        XCTAssertTrue(LearningReset.shouldReset(requested: 100, handled: nil, isComposing: false))
        XCTAssertTrue(LearningReset.shouldReset(requested: 100, handled: 99.5, isComposing: false))
    }

    func testRequestAlreadyHandledMeansNoReset() {
        XCTAssertFalse(LearningReset.shouldReset(requested: 100, handled: 100, isComposing: false), "同じ頼みで 2 回消さない")
        XCTAssertFalse(LearningReset.shouldReset(requested: 100, handled: 200, isComposing: false))
    }

    func testNoResetWhileComposing() {
        XCTAssertFalse(LearningReset.shouldReset(requested: 100, handled: nil, isComposing: true))
        XCTAssertFalse(LearningReset.shouldReset(requested: 100, handled: 50, isComposing: true))
        // Clear once typing is finished
        XCTAssertTrue(LearningReset.shouldReset(requested: 100, handled: 50, isComposing: false))
    }

    /// Trace the flow "the app asks → the keyboard clears → ask again" by values only
    func testRequestHandleRequestAgain() {
        var handled: Double?
        let first = LearningReset.request(now: Date(timeIntervalSince1970: 1_000))
        XCTAssertTrue(LearningReset.shouldReset(requested: LearningReset.requestedAt, handled: handled, isComposing: false))
        handled = first
        XCTAssertFalse(LearningReset.shouldReset(requested: LearningReset.requestedAt, handled: handled, isComposing: false))
        let second = LearningReset.request(now: Date(timeIntervalSince1970: 2_000))
        XCTAssertTrue(LearningReset.shouldReset(requested: LearningReset.requestedAt, handled: handled, isComposing: false))
        handled = second
        XCTAssertFalse(LearningReset.shouldReset(requested: LearningReset.requestedAt, handled: handled, isComposing: false))
    }

    // MARK: - Marker

    func testNothingRequestedByDefault() {
        XCTAssertNil(LearningReset.requestedAt)
        XCTAssertNil(LearningReset.doneAt)
        XCTAssertEqual(LearningReset.status(requested: LearningReset.requestedAt, done: LearningReset.doneAt), .none)
    }

    func testRequestWritesTheMark() {
        let time = LearningReset.request(now: Date(timeIntervalSince1970: 1_768_003_200))
        XCTAssertEqual(time, 1_768_003_200)
        XCTAssertEqual(LearningReset.requestedAt, 1_768_003_200)
        XCTAssertEqual(AppGroup.defaults.double(forKey: requestedKey), 1_768_003_200, "App Group に書く")
        XCTAssertNil(LearningReset.doneAt)
    }

    func testRequestDoesNotTouchUserDictionary() {
        let words = [UserDictionaryEntry(word: "札幌", reading: "さっぽろ")]
        UserDictionaryStore.save(words)
        LearningReset.request()
        XCTAssertEqual(UserDictionaryStore.load(), words)
    }

    func testMarkDone() {
        let time = LearningReset.request(now: Date(timeIntervalSince1970: 500))
        LearningReset.markDone(time)
        XCTAssertEqual(LearningReset.doneAt, 500)
    }

    func testInvalidMarksAreIgnored() {
        AppGroup.defaults.set(0.0, forKey: requestedKey)
        XCTAssertNil(LearningReset.requestedAt)
        AppGroup.defaults.set(-5.0, forKey: requestedKey)
        XCTAssertNil(LearningReset.requestedAt)
        AppGroup.defaults.set(Double.infinity, forKey: requestedKey)
        XCTAssertNil(LearningReset.requestedAt)
        AppGroup.defaults.set(Double.nan, forKey: doneKey)
        XCTAssertNil(LearningReset.doneAt)
    }

    func testStatus() {
        XCTAssertEqual(LearningReset.status(requested: nil, done: nil), .none)
        XCTAssertEqual(LearningReset.status(requested: nil, done: 10), .none)
        XCTAssertEqual(LearningReset.status(requested: 100, done: nil), .pending(Date(timeIntervalSince1970: 100)))
        // The "cleared" of a previous request does not count for the current request
        XCTAssertEqual(LearningReset.status(requested: 100, done: 50), .pending(Date(timeIntervalSince1970: 100)))
        XCTAssertEqual(LearningReset.status(requested: 100, done: 100), .done(Date(timeIntervalSince1970: 100)))
        XCTAssertEqual(LearningReset.status(requested: 100, done: 150), .done(Date(timeIntervalSince1970: 100)))
    }

    // MARK: - Files to delete

    func testLearningFileNames() {
        for name in [
            "dictionary.loudstxt3", "memory.loudschars2", "memory.memorymetadata", "memory.louds",
            "x.loudstxt3.2", "x.loudschars2.2", "x.memorymetadata.2", "x.louds.2", "memory.pause", "learningMemory.txt",
        ] {
            XCTAssertTrue(LearningReset.isLearningFile(name), name)
        }
        for name in ["readme.txt", "data.json", "userDictionary", "x.loudstxt", "memory.louds.3", "learningMemory.txt.bak", ""] {
            XCTAssertFalse(LearningReset.isLearningFile(name), name)
        }
    }

    func testRemovesOnlyLearningFiles() throws {
        let learning = ["a.loudstxt3", "a.loudschars2", "a.memorymetadata", "learningMemory.txt", "a.pause", "old.louds"]
        let others = ["keep.txt", "settings.json"]
        for name in learning + others {
            try Data("x".utf8).write(to: directory.appendingPathComponent(name))
        }
        XCTAssertEqual(try LearningReset.removeLearningFiles(in: directory), learning.count)
        let left = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        XCTAssertEqual(left, others.sorted())
        // Running it again does nothing
        XCTAssertEqual(try LearningReset.removeLearningFiles(in: directory), 0)
    }

    func testRemoveInMissingOrEmptyDirectoryDoesNothing() throws {
        XCTAssertEqual(try LearningReset.removeLearningFiles(in: directory), 0)
        XCTAssertEqual(try LearningReset.removeLearningFiles(in: directory.appendingPathComponent("none")), 0)
    }
}
