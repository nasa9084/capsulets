import UIKit

/// A text field for tests. It imitates, on a string, the operations the keyboard performs on an iOS text field
/// (entering text, deleting, showing composing text)
final class FakeTextProxy: NSObject, UITextDocumentProxy, ObservableObject {
    /// Committed text before the cursor
    @Published private(set) var before = ""
    /// Text after the cursor
    @Published private(set) var after = ""
    /// Composing (underlined) text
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

    /// The app side empties the field (for example, when sent in LINE). The composing text is erased with it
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

    /// As in a real text field, the amounts to move are counted in UTF-16 units (an emoji counts as 2 or more for one character)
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

    /// If there is composing text, replace it (same as an iOS text field)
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
