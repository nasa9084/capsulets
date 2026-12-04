import XCTest
@testable import KeyboardTestHost

@MainActor
final class DeleteLineTests: XCTestCase {
    private var state: KeyboardState!
    private var proxy: FakeTextProxy!

    override func setUp() async throws {
        state = KeyboardState()
        proxy = FakeTextProxy()
        state.proxyOverride = proxy
    }

    /// Deleting to the start or end of the line proceeds while waiting briefly for it to be reflected in the text field, so wait until it finishes
    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    func testDeleteToLineStartStopsAtNewline() async throws {
        proxy.reset(before: "abc\ndef")
        state.deleteToLineStart()
        try await settle()
        XCTAssertEqual(proxy.before, "abc\n")
    }

    func testDeleteToLineStartAtLineStartDoesNothing() async throws {
        proxy.reset(before: "abc\n", after: "def")
        state.deleteToLineStart()
        try await settle()
        XCTAssertEqual(proxy.committed, "abc\ndef")
    }

    func testDeleteToLineStartKeepsTextAfterCursor() async throws {
        proxy.reset(before: "abcd", after: "ef")
        state.deleteToLineStart()
        try await settle()
        XCTAssertEqual(proxy.before, "")
        XCTAssertEqual(proxy.after, "ef")
    }

    func testDeleteToLineStartWhileComposingClearsOnlyComposingText() async throws {
        proxy.reset(before: "abc")
        state.inputKana("あ")
        state.inputKana("い")
        state.deleteToLineStart()
        try await settle()
        XCTAssertFalse(state.isComposing)
        XCTAssertEqual(proxy.marked, "")
        XCTAssertEqual(proxy.committed, "abc")
    }

    func testDeleteToLineEndStopsAtNewline() async throws {
        proxy.reset(before: "ab", after: "cd\nef")
        state.deleteToLineEnd()
        try await settle()
        XCTAssertEqual(proxy.before, "ab")
        XCTAssertEqual(proxy.after, "\nef")
    }

    func testDeleteToLineEndAtLineEndDeletesOneNewline() async throws {
        proxy.reset(before: "ab", after: "\nef")
        state.deleteToLineEnd()
        try await settle()
        XCTAssertEqual(proxy.committed, "abef")
        XCTAssertEqual(proxy.before, "ab")
    }

    func testDeleteToLineEndAtEndOfTextDoesNothing() async throws {
        proxy.reset(before: "ab")
        state.deleteToLineEnd()
        try await settle()
        XCTAssertEqual(proxy.committed, "ab")
    }

    /// An emoji counts as 2 or more in the text field's counting (UTF-16). It must delete exactly up to the end of the line
    func testDeleteToLineEndWithEmoji() async throws {
        proxy.reset(before: "a", after: "😀👨‍👩‍👧x\ny")
        state.deleteToLineEnd()
        try await settle()
        XCTAssertEqual(proxy.before, "a")
        XCTAssertEqual(proxy.after, "\ny")
    }
}

@MainActor
final class ClipboardTests: XCTestCase {
    private var state: KeyboardState!
    private var proxy: FakeTextProxy!

    override func setUp() async throws {
        state = KeyboardState()
        proxy = FakeTextProxy()
        state.proxyOverride = proxy
        UIPasteboard.general.string = "コピーした文字"
    }

    override func tearDown() async throws {
        state.commitAsIs()
        UIPasteboard.general.items = []
    }

    func testButtonIsAvailableOnlyWithFullAccess() {
        state.hasFullAccessOverride = false
        state.refreshClipboard()
        XCTAssertFalse(state.canInsertClipboard)
        state.hasFullAccessOverride = true
        state.refreshClipboard()
        XCTAssertTrue(state.canInsertClipboard)
    }

    func testButtonIsUnavailableWhenClipboardIsEmpty() {
        UIPasteboard.general.items = []
        state.hasFullAccessOverride = true
        state.refreshClipboard()
        XCTAssertFalse(state.canInsertClipboard)
    }

    func testInsertClipboardTypesTheTextAtCursor() {
        proxy.reset(before: "前", after: "後")
        state.insertClipboard()
        XCTAssertEqual(proxy.before, "前コピーした文字")
        XCTAssertEqual(proxy.after, "後")
    }

    func testInsertClipboardCommitsComposingTextFirst() {
        state.inputKana("あ")
        state.insertClipboard()
        XCTAssertEqual(proxy.committed, "あコピーした文字")
        XCTAssertEqual(proxy.marked, "")
        XCTAssertFalse(state.isComposing)
    }

    func testInsertClipboardKeepsNewlines() {
        UIPasteboard.general.string = "1行目\n2行目"
        state.insertClipboard()
        XCTAssertEqual(proxy.committed, "1行目\n2行目")
    }
}
