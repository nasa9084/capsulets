import Foundation

/// The procedure for clearing conversion learning (the record of which candidates were chosen).
///
/// Learning lives inside the keyboard extension (a place the app cannot touch), so the app only writes a "please clear" marker
/// to the App Group, and the keyboard sees it the next time it appears and clears it itself.
/// - App: writes requestedAt (the time of the request) to the App Group
/// - Keyboard: if there is a requestedAt newer than the handledAt it remembers internally (the request time it last cleared for), it clears,
///   and sets handledAt to requestedAt. It never clears twice for one request, and until clearing finishes it tries again the next time it appears
/// - If the keyboard has Full Access, it writes to the App Group that it cleared, as doneAt (so the app can show "cleared").
///   Without Full Access it cannot write to the App Group, so the app cannot know whether it was cleared
enum LearningReset {
    private static let storage = CapsuletStorage(prefix: "keyboard")
    private static let requestedKey = "learningResetRequestedAt"
    private static let doneKey = "learningResetDoneAt"
    /// The key stored in a place only the keyboard extension reads (the extension's own UserDefaults)
    static let handledKey = "keyboard.learningResetHandledAt"
    static let attemptsKey = "keyboard.learningResetAttempts"
    /// The number of attempts before giving up when clearing keeps failing (so it does not retry the same request forever)
    static let maxAttempts = 3

    // MARK: - App side

    /// Ask for clearing. Returns the time of the request
    @discardableResult
    static func request(now: Date = Date()) -> Double {
        let time = now.timeIntervalSince1970
        storage.defaults.set(time, forKey: storage.key(requestedKey))
        return time
    }

    static var requestedAt: Double? {
        value(storage.defaults.double(forKey: storage.key(requestedKey)))
    }

    static var doneAt: Double? {
        value(storage.defaults.double(forKey: storage.key(doneKey)))
    }

    /// Write that the keyboard finished clearing (needs Full Access to write, but it is fine if it cannot be written)
    static func markDone(_ requested: Double) {
        storage.defaults.set(requested, forKey: storage.key(doneKey))
    }

    private static func value(_ number: Double) -> Double? {
        number > 0 && number.isFinite ? number : nil
    }

    // MARK: - Rules (decided by values only, so they can be unit tested)

    /// Whether to clear now. Clear if requested and that request has not yet been handled. Do not clear while composing (clear the next time it appears)
    static func shouldReset(requested: Double?, handled: Double?, isComposing: Bool) -> Bool {
        guard let requested, !isComposing else { return false }
        return requested > (handled ?? 0)
    }

    /// The state shown in the app
    enum Status: Equatable {
        /// Not requested
        case none
        /// Requested, but whether it was cleared is not yet known (it will be cleared the next time the keyboard opens)
        case pending(Date)
        /// The keyboard cleared it (known only when Full Access is on)
        case done(Date)
    }

    static func status(requested: Double?, done: Double?) -> Status {
        guard let requested else { return .none }
        if let done, done >= requested {
            return .done(Date(timeIntervalSince1970: requested))
        }
        return .pending(Date(timeIntervalSince1970: requested))
    }

    /// Whether this is a learning file. Same set as LongTermLearningMemory.reset in the conversion engine (AzooKeyKanaKanjiConverter 0.11.2)
    /// (learning data, temporary files being written, .pause, and learning files of older versions)
    static func isLearningFile(_ name: String) -> Bool {
        let suffixes = [
            ".loudstxt3", ".loudschars2", ".memorymetadata", ".louds",
            ".loudstxt3.2", ".loudschars2.2", ".memorymetadata.2", ".louds.2",
            ".pause", "learningMemory.txt",
        ]
        return suffixes.contains { name.hasSuffix($0) }
    }

    /// Delete the learning files in the learning storage location. Returns the number deleted
    static func removeLearningFiles(in directory: URL) throws -> Int {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return 0 }
        var removed = 0
        for file in try fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        where isLearningFile(file.lastPathComponent) {
            try fileManager.removeItem(at: file)
            removed += 1
        }
        return removed
    }
}
