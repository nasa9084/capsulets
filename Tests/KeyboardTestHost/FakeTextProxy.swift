import UIKit

/// テスト用の入力欄。キーボードが iOS の入力欄に対して行う操作（文字を入れる・消す・変換中の文字を出す）を、
/// 文字列の上でまねる
final class FakeTextProxy: NSObject, UITextDocumentProxy, ObservableObject {
    /// カーソルより前の、確定した文字
    @Published private(set) var before = ""
    /// カーソルより後ろの文字
    @Published private(set) var after = ""
    /// 変換中（下線つき）の文字
    @Published private(set) var marked = ""

    var committed: String { before + after }

    /// Mimics a field in the middle of an autocompletion rewrite (e.g. the Firefox address bar):
    /// the field has text (hasText stays true), but the text before and after the cursor is momentarily empty
    var hidesContextDuringCompletion = false

    func reset(before: String = "", after: String = "") {
        self.before = before
        self.after = after
        marked = ""
    }

    /// アプリの側が入力欄を空にする（LINE で送信したときなど）。変換中の文字も一緒に消える
    func clearByHostApp() {
        hidesContextDuringCompletion = false
        before = ""
        after = ""
        marked = ""
    }

    // MARK: - UITextDocumentProxy

    var documentContextBeforeInput: String? { hidesContextDuringCompletion ? "" : before + marked }
    var documentContextAfterInput: String? { hidesContextDuringCompletion ? "" : after }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()

    /// 本物の入力欄と同じく、動かす量は UTF-16 の単位で数える（絵文字は 1 文字で 2 以上になる）
    func adjustTextPosition(byCharacterOffset offset: Int) {
        var remaining = abs(offset)
        if offset < 0 {
            while let character = before.last, remaining >= character.utf16.count {
                remaining -= character.utf16.count
                after.insert(before.removeLast(), at: after.startIndex)
            }
        } else {
            while let character = after.first, remaining >= character.utf16.count {
                remaining -= character.utf16.count
                before.append(after.removeFirst())
            }
        }
    }

    func setMarkedText(_ markedText: String, selectedRange: NSRange) {
        marked = markedText
    }

    func unmarkText() {
        before += marked
        marked = ""
    }

    // MARK: - UIKeyInput

    var hasText: Bool { !before.isEmpty || !marked.isEmpty || !after.isEmpty }

    /// 変換中の文字があるときは、それと入れ替える（iOS の入力欄と同じ）
    func insertText(_ text: String) {
        marked = ""
        before += text
    }

    func deleteBackward() {
        if !marked.isEmpty {
            marked.removeLast()
        } else if !before.isEmpty {
            before.removeLast()
        }
    }
}
