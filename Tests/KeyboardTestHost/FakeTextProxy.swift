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

    func reset(before: String = "", after: String = "") {
        self.before = before
        self.after = after
        marked = ""
    }

    // MARK: - UITextDocumentProxy

    var documentContextBeforeInput: String? { before + marked }
    var documentContextAfterInput: String? { after }
    var selectedText: String? { nil }
    var documentInputMode: UITextInputMode? { nil }
    var documentIdentifier = UUID()

    func adjustTextPosition(byCharacterOffset offset: Int) {
        if offset < 0 {
            let count = min(-offset, before.count)
            after = String(before.suffix(count)) + after
            before.removeLast(count)
        } else {
            let count = min(offset, after.count)
            before += String(after.prefix(count))
            after.removeFirst(count)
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
