/// Look up emoji by name (the part inside :thinking_face:)
enum EmojiNames {
    struct Entry {
        let name: String
        let emoji: String
    }

    /// Load the table on first use
    private static let entries: [Entry] = EmojiNameData.table.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: " ")
        return parts.count == 2 ? Entry(name: String(parts[0]), emoji: String(parts[1])) : nil
    }

    private static let byName = Dictionary(entries.map { ($0.name, $0.emoji) }) { first, _ in first }

    /// Emoji whose name matches exactly
    static func emoji(named name: String) -> String? {
        byName[name]
    }

    /// Names starting with query come first, then those containing it elsewhere. Each emoji appears only once
    static func search(_ query: String, limit: Int) -> [Entry] {
        var seen = Set<String>()
        var prefixMatches: [Entry] = []
        var otherMatches: [Entry] = []
        for entry in entries where entry.name.contains(query) {
            if entry.name.hasPrefix(query) {
                prefixMatches.append(entry)
            } else {
                otherMatches.append(entry)
            }
        }
        // The shorter the name, the closer it is to what was typed
        prefixMatches.sort { $0.name.count < $1.name.count }
        return (prefixMatches + otherMatches).filter { seen.insert($0.emoji).inserted }.prefix(limit).map { $0 }
    }
}
