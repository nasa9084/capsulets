import AudioToolbox
import KanaKanjiConverterModuleWithDefaultDictionary
import SwiftUI
import UIKit

/// Keyboard state and input handling. Kana-kanji conversion is left to AzooKeyKanaKanjiConverter
final class KeyboardState: ObservableObject {
    enum Tab {
        case kana
        case english
        case number

        /// The name shown on the switch key
        var title: String {
            switch self {
            case .kana: "あいう"
            case .english: "ABC"
            case .number: "☆123"
            }
        }
    }

    /// The key layout. Switched with the globe key
    enum Layout: String {
        case flick
        case qwerty
    }

    /// QWERTY shift state
    enum Shift {
        case off
        /// Capitalize only the next character
        case once
        /// Stay capitalized
        case locked
    }

    private static let layoutKey = "keyboard.layout"

    @Published var tab: Tab = .kana
    /// Use the layout that was last used next time too
    @Published private(set) var layout =
        Layout(rawValue: UserDefaults.standard.string(forKey: layoutKey) ?? "") ?? .flick
    @Published private(set) var shift: Shift = .off
    /// Page of QWERTY numbers and symbols (0: numbers, 1: symbols)
    @Published private(set) var symbolPage = 0

    init() {
        Self.liveCount += 1
        KeyboardLog.add("状態を作成（生きている数: \(Self.liveCount)）")
        // QWERTY has no Japanese, so start with English
        if layout == .qwerty {
            tab = .english
        }
    }

    deinit {
        Self.liveCount -= 1
        KeyboardLog.add("状態を破棄（生きている数: \(Self.liveCount)）")
    }
    @Published var needsGlobeKey = false
    @Published private(set) var candidates: [Candidate] = []
    @Published private(set) var isComposing = false
    /// Flick display, candidate selection, and confirm key colors (read from the app's settings)
    @Published private(set) var accent = Color(hex: KeyboardSettings.accentColor)
    /// Where to place the keyboard on wide screens
    @Published private(set) var wideAlignment = KeyboardSettings.wideAlignment
    /// Whether the conversion candidates are spread over the whole keyboard (opened with the "convert" key while typing)
    @Published private(set) var isCandidatePanelOpen = false
    /// The candidate selected with "convert" / "next candidate"
    @Published private(set) var selectedCandidate: Int?
    /// The text being typed and the range of it to convert (shown above the candidate list)
    @Published private(set) var composingText = ""
    @Published private(set) var targetText = ""

    /// For displaying the key being pressed
    let flick = FlickModel()
    /// English word completion candidates (QWERTY letters; shown only while typing a word)
    @Published private(set) var completions: [String] = []
    /// The English word being typed
    private var englishWord = ""
    private var didInsertSpaceAfterCompletion = false
    /// The emoji name being typed after ":" (nil when not typing one)
    private var emojiQuery: String?
    /// Emoji matching the name, shown in the candidate bar
    private var emojiMatches: [EmojiNames.Entry] = []
    private let textChecker = UITextChecker()

    /// Characters shown in the candidate bar. Conversion candidates while composing, otherwise English word completions
    var barItems: [String] {
        isComposing ? candidates.map(\.text) : completions
    }

    func tapBarItem(_ index: Int) {
        KeyboardLog.add("候補を選択")
        if isComposing {
            tapCandidate(index)
        } else {
            tapCompletion(index)
        }
    }

    /// The emoji list
    let emoji = EmojiModel()
    @Published private(set) var isEmojiVisible = false
    /// The snippet list shown by long-pressing the globe key
    let snippetMenu = SnippetMenuModel()

    weak var controller: UIInputViewController?

    /// What to use in place of a real text field during tests
    var proxyOverride: (any UITextDocumentProxy)?

    private var proxy: (any UITextDocumentProxy)? { proxyOverride ?? controller?.textDocumentProxy }
    /// The conversion engine. Loading the dictionary runs, so do not create it until the first input.
    /// Recreating it reloads the dictionary each time and memory grows, so create just one per process and reuse it
    private static var sharedConverter: KanaKanjiConverter?
    private var converterStorage: KanaKanjiConverter? {
        get { Self.sharedConverter }
        set { Self.sharedConverter = newValue }
    }
    private var converter: KanaKanjiConverter {
        if let converterStorage {
            return converterStorage
        }
        KeyboardLog.add("変換エンジンの準備を開始")
        let start = Date()
        let converter = KanaKanjiConverter.withDefaultDictionary()
        KeyboardLog.add("変換エンジンの準備完了（\(Int(Date().timeIntervalSince(start) * 1000))ms）")
        converterStorage = converter
        // A newly created conversion engine does not yet have the user dictionary
        Self.importedUserDictionary = nil
        syncUserDictionary()
        return converter
    }

    /// The number of KeyboardState instances currently alive. Incremented in init and decremented in deinit (so logs and tests can check that closed screens are not left behind)
    private(set) static var liveCount = 0

    /// When the keyboard terminates, release everything large (memory is freed even if this state remains held by something)
    func tearDown() {
        if isComposing {
            converterStorage?.stopComposition()
        }
        converterStorage?.commitUpdateLearningData()
        composing = ComposingText()
        candidates = []
        completions = []
        emoji.releaseCache()
        // Make sure the display model does not stay around holding the key handling (which holds this state)
        flick.reset()
        snippetMenu.hide()
        controller = nil
    }

    /// When not composing, release the conversion engine and recreatable caches to free memory
    /// Release the conversion engine only on a low-memory warning (releasing it on every close would make memory grow from recreating it)
    func releaseMemory(reason: String, includingConverter: Bool) {
        if !isEmojiVisible {
            emoji.releaseCache()
        }
        guard !isComposing, converterStorage != nil else { return }
        guard includingConverter else {
            converterStorage?.commitUpdateLearningData()
            return
        }
        converterStorage?.commitUpdateLearningData()
        converterStorage = nil
        Self.importedUserDictionary = nil
        KeyboardLog.add("変換エンジンを解放（\(reason)）")
    }
    private var composing = ComposingText()

    /// Where learning data is saved (the keyboard extension's own area; writable without Full Access)
    static let learningDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("KanaKanji", isDirectory: true)

    private lazy var options: ConvertRequestOptions = {
        let directory = Self.learningDirectory
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ConvertRequestOptions(
            N_best: 10,
            requireJapanesePrediction: true,
            requireEnglishPrediction: false,
            keyboardLanguage: .ja_JP,
            learningType: .inputAndOutput,
            memoryDirectoryURL: directory,
            sharedContainerURL: directory,
            textReplacer: .withDefaultEmojiDictionary(),
            specialCandidateProviders: KanaKanjiConverter.defaultSpecialCandidateProviders,
            zenzaiMode: .off, // Switch here when trying Zenzai (neural conversion)
            metadata: .init(versionString: "Capsulets Keyboard")
        )
    }()

    /// Each time the keyboard appears, reload the settings changed in the app
    func reloadSettings() {
        refreshClipboard()
        let color = Color(hex: KeyboardSettings.accentColor)
        if color != accent {
            accent = color
        }
        let alignment = KeyboardSettings.wideAlignment
        if alignment != wideAlignment {
            wideAlignment = alignment
        }
        Self.userDictionary = UserDictionaryStore.load()
        syncUserDictionary()
        resetLearningIfRequested()
    }

    // MARK: - User dictionary

    /// Words registered in the app (reloaded each time the keyboard appears)
    private static var userDictionary: [UserDictionaryEntry] = []
    /// The words already put into the current conversion engine (not re-added if unchanged)
    private static var importedUserDictionary: [UserDictionaryEntry]?

    /// Put the registered words into the conversion engine. If the engine has not been created yet, they are put in when it is created
    /// (the dictionary is not loaded just for the user dictionary)
    private func syncUserDictionary() {
        guard let converter = converterStorage, Self.importedUserDictionary != Self.userDictionary else { return }
        converter.importDynamicUserDictionary(Self.dicdata(for: Self.userDictionary))
        Self.importedUserDictionary = Self.userDictionary
        KeyboardLog.add("ユーザー辞書を読み込んだ（\(Self.userDictionary.count)語）")
    }

    /// The form passed to the conversion engine. The part of speech is proper noun and the weight is the same as azooKey's own user dictionary (-5).
    /// They appear as conversion candidates when exactly the reading is typed, and as prediction candidates when part of the reading is typed
    static func dicdata(for entries: [UserDictionaryEntry]) -> [DicdataElement] {
        UserDictionary.converterEntries(entries).map {
            DicdataElement(word: $0.word, ruby: $0.katakanaReading, cid: CIDData.固有名詞.cid, mid: MIDData.一般.mid, value: -5)
        }
    }

    // MARK: - Clearing learning

    /// If "Clear learning" was pressed in the app, clear the learning (checked each time the keyboard appears, when not composing)
    private func resetLearningIfRequested() {
        let defaults = UserDefaults.standard
        let handled = defaults.double(forKey: LearningReset.handledKey)
        let requested = LearningReset.requestedAt
        guard LearningReset.shouldReset(requested: requested, handled: handled > 0 ? handled : nil, isComposing: isComposing),
              let requested
        else { return }
        // If the conversion engine keeps what it learned, it writes it back to the file later, so clear inside the engine too
        converterStorage?.resetMemory()
        do {
            let removed = try LearningReset.removeLearningFiles(in: Self.learningDirectory)
            KeyboardLog.add("変換の学習を消した（ファイル \(removed)個）")
        } catch {
            // If clearing failed, try again the next time the keyboard appears. If it keeps failing, give up after a fixed number of attempts
            let attempts = defaults.integer(forKey: LearningReset.attemptsKey) + 1
            defaults.set(attempts, forKey: LearningReset.attemptsKey)
            let code = (error as NSError).code
            guard attempts >= LearningReset.maxAttempts else {
                KeyboardLog.add("変換の学習を消せなかった（\(code)）。次にキーボードが出たときにもう一度試す")
                return
            }
            KeyboardLog.add("変換の学習を消せなかった（\(code)）。\(attempts)回試したのであきらめる")
        }
        defaults.set(requested, forKey: LearningReset.handledKey)
        defaults.set(0, forKey: LearningReset.attemptsKey)
        LearningReset.markDone(requested)
    }

    // MARK: - Typing sounds

    /// The same system sounds as the standard iOS keyboard
    enum KeySound: SystemSoundID {
        /// Character keys
        case input = 1104
        /// Delete key
        case delete = 1155
        /// Function keys such as space, return, and switch
        case function = 1156
    }

    /// Play a typing sound. A keyboard extension can play it only when "Allow Full Access" is on
    func playSound(_ sound: KeySound) {
        guard controller?.hasFullAccess == true else { return }
        AudioServicesPlaySystemSound(sound.rawValue)
    }

    // MARK: - Input from keys

    /// Characters subject to conversion, such as kana and punctuation
    func inputKana(_ text: String) {
        playSound(.input)
        resetCompletion()
        composing.insertAtCursorPosition(text, inputStyle: .direct)
        refresh()
    }

    /// Characters entered as is, such as digits and symbols
    func inputDirect(_ text: String) {
        playSound(.input)
        resetCompletion(keepsEmojiQuery: true)
        commitAsIs()
        proxy?.insertText(text)
        trackEmojiName(text)
        if emojiQuery != nil || !emojiMatches.isEmpty {
            updateCompletions()
        }
    }

    /// Flick letter keys. Uppercase while shifted is already applied on the key side, so enter it as is and reset the shift
    func inputFlickEnglish(_ text: String) {
        inputDirect(text)
        if shift == .once {
            shift = .off
        }
    }

    /// Enter a snippet. If composing, commit as hiragana first and then enter it
    // MARK: - Clipboard

    /// Whether the clipboard has text and it is readable (Full Access is on).
    /// Reading the contents can make iOS show a confirmation, so here we only check "whether there is text"
    @Published private(set) var canInsertClipboard = false

    /// What decides whether Full Access is on during tests
    var hasFullAccessOverride: Bool?

    func refreshClipboard() {
        let hasFullAccess = hasFullAccessOverride ?? (controller?.hasFullAccess == true)
        let available = hasFullAccess && UIPasteboard.general.hasStrings
        if available != canInsertClipboard {
            canInsertClipboard = available
        }
    }

    /// Enter the clipboard's text as if typed with the keys (it goes in even in fields that do not allow pasting)
    func insertClipboard() {
        guard let text = UIPasteboard.general.string, !text.isEmpty else {
            refreshClipboard()
            return
        }
        playSound(.input)
        resetCompletion()
        commitAsIs()
        proxy?.insertText(text)
    }

    func insertSnippet(_ snippet: Snippet) {
        playSound(.input)
        resetCompletion()
        commitAsIs()
        proxy?.insertText(snippet.text)
    }

    /// The next tab when the switch key is pressed.
    /// Flick goes Japanese → English → Numbers → Japanese; QWERTY has no Japanese, so it is English ⇄ Numbers
    var nextTab: Tab {
        switch tab {
        case .kana: .english
        case .english: .number
        case .number: layout == .flick ? .kana : .english
        }
    }

    func switchTab() {
        playSound(.function)
        // Pages move back and forth between ":" and the name, so keep the emoji name input going
        resetCompletion(keepsEmojiQuery: true)
        commitAsIs()
        tab = nextTab
        shift = .off
        symbolPage = 0
    }

    /// Switch between flick and QWERTY
    func toggleLayout() {
        playSound(.function)
        resetCompletion()
        commitAsIs()
        layout = layout == .flick ? .qwerty : .flick
        // QWERTY starts with English, flick starts with Japanese
        tab = layout == .flick ? .kana : .english
        shift = .off
        symbolPage = 0
        UserDefaults.standard.set(layout.rawValue, forKey: Self.layoutKey)
    }

    // MARK: - Emoji

    func openEmoji() {
        playSound(.function)
        resetCompletion()
        commitAsIs()
        emoji.open()
        isEmojiVisible = true
    }

    func closeEmoji() {
        playSound(.function)
        isEmojiVisible = false
    }

    func inputEmoji(_ text: String) {
        playSound(.input)
        resetCompletion()
        proxy?.insertText(text)
        emoji.record(text)
    }

    // MARK: - QWERTY

    /// QWERTY letter keys. Enter the typed character as is
    func inputQwerty(_ key: String) {
        let text = shift == .off ? key : key.uppercased()
        let word = englishWord
        // If punctuation is typed right after a space inserted by completion, remove the space (do not produce "word .")
        if didInsertSpaceAfterCompletion, ".,?!:;".contains(key) {
            proxy?.deleteBackward()
        }
        inputDirect(text)
        if tab == .english, key.first?.isLetter == true {
            englishWord = word + text
            updateCompletions()
        }
        if shift == .once {
            shift = .off
        }
    }

    // MARK: - English word completion (QWERTY letters)

    /// When a completion candidate is tapped. Replace the word being typed with the candidate and insert a space
    func tapCompletion(_ index: Int) {
        guard completions.indices.contains(index) else { return }
        playSound(.function)
        if emojiMatches.indices.contains(index), let query = emojiQuery {
            // Replace ":name" with the emoji
            let emoji = emojiMatches[index].emoji
            for _ in 0..<(query.count + 1) {
                proxy?.deleteBackward()
            }
            proxy?.insertText(emoji)
            self.emoji.record(emoji)
            resetCompletion()
            return
        }
        let completion = completions[index]
        for _ in 0..<englishWord.count {
            proxy?.deleteBackward()
        }
        proxy?.insertText(completion + " ")
        resetCompletion()
        didInsertSpaceAfterCompletion = true
    }

    private func resetCompletion(keepsEmojiQuery: Bool = false) {
        if !keepsEmojiQuery {
            emojiQuery = nil
            emojiMatches = []
        }
        englishWord = ""
        didInsertSpaceAfterCompletion = false
        if !completions.isEmpty {
            completions = []
        }
    }

    /// From the iOS dictionary, get the possible continuations of the word being typed and candidate corrections for misspellings
    private func updateCompletions() {
        // While typing ":name", show emoji matching the name
        if let query = emojiQuery, query.count >= 2 {
            emojiMatches = EmojiNames.search(query, limit: 40)
                .filter { EmojiModel.isSupported($0.emoji) }
                .prefix(20)
                .map { $0 }
            completions = emojiMatches.map { "\($0.emoji) \($0.name)" }
            return
        }
        emojiMatches = []
        guard !englishWord.isEmpty else {
            completions = []
            return
        }
        let word = englishWord
        let range = NSRange(location: 0, length: (word as NSString).length)
        var results = textChecker.completions(forPartialWordRange: range, in: word, language: "en_US") ?? []
        let misspelled = textChecker.rangeOfMisspelledWord(
            in: word, range: range, startingAt: 0, wrap: false, language: "en_US"
        )
        if misspelled.location != NSNotFound {
            results += textChecker.guesses(forWordRange: range, in: word, language: "en_US") ?? []
        }
        // Match the capitalization of the typed characters
        let isAllUppercase = word.count > 1 && word == word.uppercased()
        let isCapitalized = word.first?.isUppercase == true
        var seen = Set<String>()
        completions = results
            .map { isAllUppercase ? $0.uppercased() : isCapitalized ? $0.prefix(1).uppercased() + $0.dropFirst() : $0 }
            .filter { $0 != word && seen.insert($0).inserted }
            .prefix(12)
            .map { String($0) }
    }

    // MARK: - Emoji name input (:thinking_face:)

    /// Remember the characters typed after ":" so the candidate bar can show emoji matching the name.
    /// Conversion happens only by tapping a candidate, and the closing ":" does not convert
    private func trackEmojiName(_ text: String) {
        if text == ":" {
            // A ":" after a name is the close, so it ends. Otherwise it is the start of a name
            emojiQuery = (emojiQuery ?? "").isEmpty ? "" : nil
            return
        }
        guard let query = emojiQuery else { return }
        let lowered = text.lowercased()
        let isNameCharacter = lowered.count == 1 && lowered.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" || $0 == "+" || $0 == "-"
        }
        // Do not offer candidates for times like "12:30", so names starting with a digit are excluded
        let startsWithDigit = query.isEmpty && lowered.first?.isNumber == true
        emojiQuery = isNameCharacter && !startsWithDigit ? query + lowered : nil
    }

    /// Re-read the run of letters just before the cursor as the word being typed
    private func reloadEnglishWord() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, !self.isComposing, self.layout == .qwerty, self.tab == .english,
                  let before = self.proxy?.documentContextBeforeInput
            else { return }
            let letters = before.reversed().prefix { $0.isASCII && $0.isLetter }
            self.englishWord = String(letters.reversed())
            self.updateCompletions()
        }
    }

    /// No shift → capitalize only the next character → stay capitalized → no shift
    func toggleShift() {
        playSound(.function)
        switch shift {
        case .off: shift = .once
        case .once: shift = .locked
        case .locked: shift = .off
        }
    }

    func toggleSymbolPage() {
        playSound(.function)
        symbolPage = symbolPage == 0 ? 1 : 0
    }

    /// Cycle the previous character in the order "small → dakuten → handakuten"
    func modifyLastCharacter() {
        playSound(.input)
        guard isComposing,
              let last = composing.convertTargetBeforeCursor.last,
              let next = KanaTable.nextVariant(of: last)
        else { return }
        composing.deleteBackwardFromCursorPosition(count: 1)
        composing.insertAtCursorPosition(String(next), inputStyle: .direct)
        refresh()
    }

    func delete() {
        playSound(.delete)
        guard isComposing else {
            proxy?.deleteBackward()
            didInsertSpaceAfterCompletion = false
            if let query = emojiQuery {
                // Back the name up by one character. If the ":" is deleted too, stop the name input
                emojiQuery = query.isEmpty ? nil : String(query.dropLast())
                updateCompletions()
            }
            if layout == .qwerty, tab == .english {
                if englishWord.isEmpty {
                    // We have lost track of the word being typed, so re-read it from the text field
                    reloadEnglishWord()
                } else {
                    englishWord.removeLast()
                    updateCompletions()
                }
            }
            return
        }
        composing.deleteBackwardFromCursorPosition(count: 1)
        if composing.isEmpty {
            showMarkedText("")
            proxy?.unmarkText()
            finishComposition()
        } else {
            refresh()
        }
    }

    /// Delete from the cursor to the start of the line. While composing, delete all the text being composed
    func deleteToLineStart() {
        playSound(.delete)
        resetCompletion()
        if isComposing {
            showMarkedText("")
            proxy?.unmarkText()
            finishComposition()
            return
        }
        deleteBackwardToLineStart(remainingPasses: 20, previous: nil)
    }

    /// iOS only tells us the text near the cursor at a time, so delete bit by bit until the start of the line is reached
    private func deleteBackwardToLineStart(remainingPasses: Int, previous: String?) {
        guard remainingPasses > 0, let proxy, let before = proxy.documentContextBeforeInput else { return }
        if before == previous {
            // The previous deletion has not been reflected yet. Wait a bit more so as not to delete too much
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.deleteBackwardToLineStart(remainingPasses: remainingPasses - 1, previous: previous)
            }
            return
        }
        let line = before.split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        guard !line.isEmpty else { return }
        for _ in 0..<line.count {
            proxy.deleteBackward()
        }
        // If there was no newline in the visible range, we may still be mid-line, so check further
        if line.count == before.count {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                self?.deleteBackwardToLineStart(remainingPasses: remainingPasses - 1, previous: before)
            }
        }
    }

    /// Delete from the cursor to the end of the line. If already at the end of the line, delete the next newline
    func deleteToLineEnd() {
        playSound(.delete)
        resetCompletion()
        guard !isComposing, let proxy, let after = proxy.documentContextAfterInput, !after.isEmpty else { return }
        let line = after.split(separator: "\n", omittingEmptySubsequences: false).first ?? ""
        let target = line.isEmpty ? "\n" : String(line)
        // There is only an API for deleting backward, so move the cursor forward and then delete
        proxy.adjustTextPosition(byCharacterOffset: target.utf16.count)
        let count = target.count
        // Wait a little for the cursor movement to be reflected
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let proxy = self?.proxy else { return }
            for _ in 0..<count {
                proxy.deleteBackward()
            }
        }
    }

    /// Insert a space. If composing, commit as hiragana first and then insert it
    /// While composing it is "convert" (open the candidate list and select the next candidate), otherwise a space
    func space() {
        playSound(.function)
        resetCompletion()
        if isComposing {
            isCandidatePanelOpen = true
            selectNextCandidate()
            return
        }
        proxy?.insertText(" ")
    }

    /// In the candidate list, select the next candidate
    func nextCandidate() {
        playSound(.function)
        selectNextCandidate()
    }

    private func selectNextCandidate() {
        guard !candidates.isEmpty else { return }
        selectedCandidate = ((selectedCandidate ?? -1) + 1) % candidates.count
        showSelectedCandidate()
    }

    /// Close the candidate list and go back to the keys (the text being composed stays as is)
    func closeCandidatePanel() {
        playSound(.function)
        isCandidatePanelOpen = false
        selectedCandidate = nil
        refresh()
    }

    /// Show the selected candidate followed by the remaining hiragana not covered by it as the unconfirmed text
    private func showSelectedCandidate() {
        guard let index = selectedCandidate, candidates.indices.contains(index) else { return }
        var rest = composing
        rest.prefixComplete(composingCount: candidates[index].composingCount)
        let restText = rest.isEmpty ? "" : rest.convertTarget
        let text = candidates[index].text + restText
        proxy?.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
    }

    /// While composing it is "commit", otherwise a newline
    func enter() {
        playSound(.function)
        resetCompletion()
        guard isComposing else {
            proxy?.insertText("\n")
            return
        }
        if let selectedCandidate {
            // Commit with the selected candidate. If something remains, continue converting it in the candidate list
            choose(selectedCandidate)
        } else {
            commitAsIs()
        }
    }

    /// Move the cursor. While composing, shrink or extend the range to convert (from the start to the cursor)
    func moveCursor(_ offset: Int) {
        playSound(.function)
        resetCompletion()
        guard isComposing else {
            proxy?.adjustTextPosition(byCharacterOffset: offset)
            return
        }
        let moved = composing.moveCursorFromCursorPosition(count: offset)
        if composing.isAtStartIndex {
            // Do not shrink until the range becomes empty
            _ = composing.moveCursorFromCursorPosition(count: -moved)
            return
        }
        if moved != 0 {
            refresh()
        }
    }

    func nextKeyboard() {
        playSound(.function)
        resetCompletion()
        commitAsIs()
        controller?.advanceToNextInputMode()
    }

    func dismissKeyboard() {
        playSound(.function)
        resetCompletion()
        commitAsIs()
        controller?.dismissKeyboard()
    }

    // MARK: - Commit

    /// Tap a candidate to commit
    func tapCandidate(_ index: Int) {
        playSound(.function)
        choose(index)
    }

    /// Whether this is a field whose contents should not be kept in learning
    private var isSensitiveField: Bool {
        guard let type = proxy?.textContentType ?? nil else { return false }
        let sensitive: [UITextContentType] = [.password, .newPassword, .oneTimeCode, .creditCardNumber, .username]
        return sensitive.contains(type)
    }

    private func choose(_ index: Int) {
        guard candidates.indices.contains(index) else { return }
        let candidate = candidates[index]
        commitMarkedText(as: candidate.text)
        converter.setCompletedData(candidate)
        // Conversions chosen in fields such as passwords and card numbers are not kept in learning (so they do not show up later as predictions)
        if !isSensitiveField {
            converter.updateLearningData(candidate)
        }
        composing.prefixComplete(composingCount: candidate.composingCount)
        if composing.isEmpty {
            finishComposition()
        } else {
            // If the candidate covered only part of the input, continue converting the rest
            refresh()
        }
    }

    /// While composing, if the app emptied the text field (for example, sent without committing in LINE),
    /// discard the composing text. If we did not, the already-sent text would be entered again the next time something is typed
    func handleExternalTextChange() {
        refreshClipboard()
        guard isComposing else { return }
        let observation = observeField()
        switch ExternalTextChange.decide(observation) {
        case .keep:
            return
        case .discard:
            discardComposition(observation, note: "")
        case .recheck:
            // The text before and after looks empty, but the field has text (the app is in the middle of rewriting it, for example Firefox's address bar completion).
            // Discarding here would erase the text being typed. Wait a moment, look again, then decide
            KeyboardLog.add("入力欄の変化: \(observation.summary) → はっきりしないので、入力中の文字は残して少しあとで見直す")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                guard let self, self.isComposing else { return }
                let again = self.observeField()
                if ExternalTextChange.decide(again) == .discard {
                    self.discardComposition(again, note: "（見直したあと）")
                } else {
                    KeyboardLog.add("入力欄の変化: \(again.summary) → 見直しても空ではないので、入力中の文字を残した")
                }
            }
        }
    }

    private func observeField() -> ExternalTextChange.Observation {
        ExternalTextChange.Observation(
            beforeLength: (proxy?.documentContextBeforeInput ?? "").count,
            afterLength: (proxy?.documentContextAfterInput ?? "").count,
            selectedLength: (proxy?.selectedText ?? "").count,
            hasText: proxy?.hasText ?? false,
            composingLength: composing.convertTarget.count
        )
    }

    private func discardComposition(_ observation: ExternalTextChange.Observation, note: String) {
        KeyboardLog.add("入力欄の変化: \(observation.summary) → 入力欄が空にされたので、入力中の文字を破棄\(note)")
        finishComposition()
        resetCompletion()
    }

    /// Commit as hiragana without converting
    func commitAsIs() {
        guard isComposing else { return }
        commitMarkedText(as: composing.convertTarget)
        finishComposition()
    }

    /// Replace the unconfirmed text with the given text and commit it.
    /// If committing with "setMarkedText → unmarkText", then when the remainder is shown as unconfirmed again right after (partial commit),
    /// the commit is deferred, the committed text disappears, and the remainder gets committed instead.
    /// insertText replaces the unconfirmed text and commits it, so use that
    private func commitMarkedText(as text: String) {
        proxy?.insertText(text)
    }

    private func finishComposition() {
        composing = ComposingText()
        candidates = []
        isComposing = false
        isCandidatePanelOpen = false
        selectedCandidate = nil
        composingText = ""
        targetText = ""
        converterStorage?.stopComposition()
        converterStorage?.commitUpdateLearningData()
    }

    // MARK: - Display

    /// Show the composing text again with an underline (unconfirmed) and fetch the candidates again
    /// Only the part from the start to the cursor is converted. Moving the cursor with the arrow keys changes to the candidates for that range
    private func refresh() {
        isComposing = true
        let target = composing.prefixToCursorPosition()
        let text = composing.convertTarget
        // Show the range to convert as selected (when the range is the whole text, just put the cursor at the end)
        let targetLength = (target.convertTarget as NSString).length
        let isWhole = composing.isAtEndIndex
        proxy?.setMarkedText(
            text,
            selectedRange: isWhole
                ? NSRange(location: (text as NSString).length, length: 0)
                : NSRange(location: 0, length: targetLength)
        )
        let requestStart = Date()
        // While the range is being shrunk, do not show prediction candidates.
        // Predictions include readings beyond the range ("感じ" for "かん"), so choosing one would overlap the remaining text ("感じじ")
        var requestOptions = options
        requestOptions.requireJapanesePrediction = isWhole
        candidates = converter.requestCandidates(target, options: requestOptions).mainResults
        let elapsed = Date().timeIntervalSince(requestStart)
        if elapsed > 0.3 {
            KeyboardLog.add("変換に時間がかかった（\(Int(elapsed * 1000))ms、\(target.convertTarget.count)文字）")
        }
        composingText = text
        targetText = target.convertTarget
        // While the candidate list is open, keep the first candidate selected even after the range changes
        selectedCandidate = isCandidatePanelOpen && !candidates.isEmpty ? 0 : nil
        if selectedCandidate != nil {
            showSelectedCandidate()
        }
    }

    private func showMarkedText(_ text: String) {
        proxy?.setMarkedText(text, selectedRange: NSRange(location: (text as NSString).length, length: 0))
    }
}

/// The decision when the text field changes on the app's side while composing (independent of the screen, so it can be unit tested)
enum ExternalTextChange {
    /// What could be read from iOS about the text field (not the text itself, only lengths)
    struct Observation: Equatable {
        var beforeLength: Int
        var afterLength: Int
        var selectedLength: Int
        /// Whether the text field has text (iOS tells us; includes the composing text)
        var hasText: Bool
        var composingLength: Int

        /// For logging (the text is not written)
        var summary: String {
            "前\(beforeLength)・後\(afterLength)・選択\(selectedLength)文字、文字あり: \(hasText ? "はい" : "いいえ")、入力中\(composingLength)文字"
        }
    }

    enum Decision: Equatable {
        /// Keep the composing text (an ordinary change)
        case keep
        /// The text field was really emptied (for example, sent without committing in LINE). Discard the composing text
        case discard
        /// It looks empty but the text field has text. It is unclear, so look again a little later
        case recheck
    }

    static func decide(_ observation: Observation) -> Decision {
        guard observation.beforeLength == 0, observation.afterLength == 0 else { return .keep }
        // If there is selected text (such as a part added by completion), it is not empty
        guard observation.selectedLength == 0, !observation.hasText else { return .recheck }
        return .discard
    }
}
