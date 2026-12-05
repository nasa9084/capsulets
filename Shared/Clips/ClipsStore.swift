import Foundation

/// One saved clipboard entry
struct Clip: Identifiable, Codable, Hashable {
    var id = UUID()
    var text: String
    var createdAt: Date
    var pinned: Bool = false
}

/// Errors shown to the user (in the app and in Shortcuts)
enum ClipsError: Error, Equatable, LocalizedError, CustomLocalizedStringResourceConvertible {
    case emptyText
    case noClips

    var message: String {
        switch self {
        case .emptyText: "空のテキストは保存できません。テキストを渡してください。"
        case .noClips: "クリップ帳にクリップがありません。先にクリップを保存してください。"
        }
    }

    var errorDescription: String? { message }

    var localizedStringResource: LocalizedStringResource { LocalizedStringResource(stringLiteral: message) }
}

/// The pure rules of the clip notebook, on plain arrays (no storage, so they are easy to test).
/// The array order itself carries no meaning except as a tie-breaker: a clip later in the array counts as newer
enum ClipLogic {
    /// Unpinned clips kept at most. Pinned clips are never dropped automatically
    static let maxUnpinned = 200
    /// A longer text is cut to this many characters (keeps UserDefaults small)
    static let maxTextLength = 100_000

    /// Trim the edges, and cut it if it is too long. nil when nothing is left (empty or whitespace only)
    static func normalized(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.count > maxTextLength ? String(trimmed.prefix(maxTextLength)) : trimmed
    }

    static func sortedNewestFirst(_ clips: [Clip]) -> [Clip] {
        clips.enumerated()
            .sorted { a, b in
                if a.element.createdAt != b.element.createdAt { return a.element.createdAt > b.element.createdAt }
                return a.offset > b.offset
            }
            .map(\.element)
    }

    static func pinned(_ clips: [Clip]) -> [Clip] { sortedNewestFirst(clips.filter(\.pinned)) }
    static func unpinned(_ clips: [Clip]) -> [Clip] { sortedNewestFirst(clips.filter { !$0.pinned }) }

    /// The newest clip by createdAt, pinned or not
    static func latest(_ clips: [Clip]) -> Clip? { sortedNewestFirst(clips).first }

    /// Save a text.
    /// - The same text as an existing unpinned clip moves that clip to the top (no duplicate)
    /// - The same text as a pinned clip changes nothing (it is already saved, and pinned clips stay where they are)
    /// - Blank text changes nothing
    static func add(_ text: String, to clips: [Clip], now: Date = Date()) -> [Clip] {
        guard let text = normalized(text) else { return clips }
        if clips.contains(where: { $0.pinned && $0.text == text }) { return clips }
        var result = clips
        if let index = result.firstIndex(where: { !$0.pinned && $0.text == text }) {
            result[index].createdAt = now
        } else {
            result.append(Clip(text: text, createdAt: now))
        }
        return capped(result)
    }

    /// Drop the oldest unpinned clips beyond `maxUnpinned`
    static func capped(_ clips: [Clip]) -> [Clip] {
        let unpinnedClips = unpinned(clips)
        guard unpinnedClips.count > maxUnpinned else { return clips }
        let dropped = Set(unpinnedClips.dropFirst(maxUnpinned).map(\.id))
        return clips.filter { !dropped.contains($0.id) }
    }

    static func setPinned(_ pinned: Bool, id: UUID, in clips: [Clip]) -> [Clip] {
        guard let index = clips.firstIndex(where: { $0.id == id }) else { return clips }
        var result = clips
        result[index].pinned = pinned
        // Unpinning can push the unpinned count over the limit
        return pinned ? result : capped(result)
    }

    static func delete(id: UUID, in clips: [Clip]) -> [Clip] {
        clips.filter { $0.id != id }
    }

    /// Case-insensitive "contains". A blank query keeps everything. The order is kept
    static func search(_ clips: [Clip], query: String) -> [Clip] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return clips }
        return clips.filter { $0.text.localizedCaseInsensitiveContains(query) }
    }
}

/// Clip notebook data (saved in the App Group's UserDefaults, or plain UserDefaults under NO_APP_GROUP).
/// The screen and the Shortcuts intents both go through this, so they follow the same rules.
/// Every operation reads the saved data first, so a change made by another process (a Shortcuts run) is not overwritten
enum ClipsStore {
    private static let storage = CapsuletStorage(prefix: "clips")

    private enum Key {
        static let items = "items"
    }

    static func load() -> [Clip] { storage.decode([Clip].self, Key.items) ?? [] }
    static func save(_ clips: [Clip]) { storage.encode(clips, Key.items) }

    /// Each of these returns the clips after the change (already saved)

    @discardableResult
    static func add(_ text: String, now: Date = Date()) -> [Clip] {
        let clips = ClipLogic.add(text, to: load(), now: now)
        save(clips)
        return clips
    }

    @discardableResult
    static func setPinned(_ pinned: Bool, id: UUID) -> [Clip] {
        let clips = ClipLogic.setPinned(pinned, id: id, in: load())
        save(clips)
        return clips
    }

    @discardableResult
    static func delete(id: UUID) -> [Clip] {
        let clips = ClipLogic.delete(id: id, in: load())
        save(clips)
        return clips
    }

    // MARK: - Shortcuts

    /// What SaveClipIntent does. Throws `ClipsError.emptyText` for empty or whitespace-only text
    static func saveFromIntent(_ text: String, now: Date = Date()) throws {
        guard ClipLogic.normalized(text) != nil else { throw ClipsError.emptyText }
        add(text, now: now)
    }

    /// What GetLatestClipIntent does. The newest clip by createdAt (pinned or not). Throws `ClipsError.noClips` if there is none
    static func latestTextForIntent() throws -> String {
        guard let clip = ClipLogic.latest(load()) else { throw ClipsError.noClips }
        return clip.text
    }

    // MARK: - Backup and import

    /// A whole-notebook file, also handed in via `capsulets://import/clips?data=...`
    struct Export: Codable {
        var version: Int
        var clips: [Clip]
    }

    static func decodeExport(_ data: Data) throws -> Export {
        try JSONDecoder().decode(Export.self, from: data)
    }

    /// Replace everything with the exported clips (keeping the unpinned limit)
    static func applyExport(_ export: Export) {
        save(ClipLogic.capped(export.clips))
    }
}
