import SwiftUI

/// List, add, edit, and delete user dictionary words (registered words)
struct UserDictionaryListView: View {
    @State private var entries = UserDictionaryStore.load()
    /// The word being edited (an empty word when adding a new one)
    @State private var editing: EditTarget?

    private struct EditTarget: Identifiable {
        let id = UUID()
        /// The word to edit. nil when adding a new one
        let entry: UserDictionaryEntry?
    }

    var body: some View {
        List {
            Section {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    Button {
                        editing = EditTarget(entry: entry)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.word)
                                .foregroundStyle(Color.primary)
                            Text(entry.reading)
                                .font(.footnote)
                                .foregroundStyle(Color.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityIdentifier("user-dictionary-row-\(index)")
                }
                .onDelete { offsets in
                    entries.remove(atOffsets: offsets)
                }
            } footer: {
                Text("よみを打つと、登録した単語が変換の候補に出ます。よみの途中まで打ったときにも、候補に出ることがあります。\(UserDictionary.maxEntries)語まで登録できます。")
            }
        }
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView("登録した単語はありません", systemImage: "character.book.closed", description: Text("右上の＋で追加します"))
            }
        }
        .navigationTitle("単語の登録")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("追加", systemImage: "plus") {
                    editing = EditTarget(entry: nil)
                }
                .accessibilityIdentifier("user-dictionary-add")
            }
        }
        .sheet(item: $editing) { target in
            UserDictionaryEditor(entry: target.entry, existing: entries) { saved in
                if let index = entries.firstIndex(where: { $0.id == saved.id }) {
                    entries[index] = saved
                } else {
                    entries.append(saved)
                }
            }
        }
        .onChange(of: entries) { _, entries in
            UserDictionaryStore.save(entries)
        }
    }
}

/// The screen to enter a word and its reading
struct UserDictionaryEditor: View {
    /// The word to edit. nil when adding a new one
    let entry: UserDictionaryEntry?
    let existing: [UserDictionaryEntry]
    let onSave: (UserDictionaryEntry) -> Void

    @State private var word: String
    @State private var reading: String
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Field?

    private enum Field {
        case word
        case reading
    }

    init(entry: UserDictionaryEntry?, existing: [UserDictionaryEntry], onSave: @escaping (UserDictionaryEntry) -> Void) {
        self.entry = entry
        self.existing = existing
        self.onSave = onSave
        _word = State(initialValue: entry?.word ?? "")
        _reading = State(initialValue: entry?.reading ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("単語") {
                    TextField("例: 札幌市東区", text: $word)
                        .focused($focused, equals: .word)
                        .submitLabel(.next)
                        .onSubmit { focused = .reading }
                        .accessibilityIdentifier("user-dictionary-word")
                }
                Section {
                    TextField("例: さっぽろしひがしく", text: $reading)
                        .focused($focused, equals: .reading)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("user-dictionary-reading")
                } header: {
                    Text("よみ")
                } footer: {
                    Text("ひらがなで入れます（カタカナはひらがなに直します。「ー」も使えます）。英字・数字・記号はよみに使えません。")
                }
                if let error {
                    Section {
                        Text(error)
                            .foregroundStyle(Color.red)
                            .accessibilityIdentifier("user-dictionary-error")
                    }
                }
            }
            .navigationTitle(entry == nil ? "単語を追加" : "単語を編集")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(word.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            || reading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("user-dictionary-save")
                }
            }
            .onAppear { focused = entry == nil ? .word : nil }
            .onChange(of: word) { error = nil }
            .onChange(of: reading) { error = nil }
        }
    }

    private func save() {
        switch UserDictionary.validate(word: word, reading: reading, existing: existing, editingID: entry?.id) {
        case .success(let saved):
            onSave(saved)
            dismiss()
        case .failure(let failure):
            error = failure.errorDescription
        }
    }
}

#Preview {
    NavigationStack {
        UserDictionaryListView()
    }
}
