import Foundation

/// Snippets that can be entered from the keyboard
struct Snippet: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
}

/// Where snippets are saved (edited in the app and read by the keyboard extension; App Group UserDefaults)
enum SnippetStore {
    private static let storage = CapsuletStorage(prefix: "keyboard")
    private static let key = "snippets"

    static func load() -> [Snippet] { storage.decode([Snippet].self, key) ?? [] }
    static func save(_ snippets: [Snippet]) { storage.encode(snippets, key) }
}
