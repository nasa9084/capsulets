import SwiftUI

/// The keyboard's test-typing field and settings (the usage instructions are in docs/keyboard-guide.md)
struct KeyboardGuideView: View {
    @State private var text = ""
    @State private var deleteFlickDistance = KeyboardSettings.deleteFlickDistance
    @State private var accentColor = KeyboardSettings.accentColor
    @State private var wideAlignment = KeyboardSettings.wideAlignment
    // Exporting and importing data (for carrying over to another app)
    @State private var backupDocument: JSONBackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingImport: KeyboardBackup?
    @State private var backupMessage: String?
    // Clear conversion learning
    @State private var isConfirmingLearningReset = false
    @State private var learningResetStatus = LearningReset.status(requested: LearningReset.requestedAt, done: LearningReset.doneAt)

    var body: some View {
        NavigationStack {
            Form {
                Section("試し打ち") {
                    TextEditor(text: $text)
                        .frame(minHeight: 140)
                    Button("消去", role: .destructive) { text = "" }
                        .disabled(text.isEmpty)
                }
                Section {
                    NavigationLink("定型文") {
                        SnippetListView()
                    }
                    NavigationLink("キーボードのログ") {
                        KeyboardLogView()
                    }
                }
                Section {
                    Picker("キーボードの色", selection: $accentColor) {
                        ForEach(KeyboardSettings.accentColorChoices, id: \.hex) { choice in
                            Label {
                                Text(choice.title)
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(Color(hex: choice.hex))
                            }
                            .tag(choice.hex)
                        }
                    }
                    .pickerStyle(.navigationLink)
                } footer: {
                    Text("フリックしたときの表示、変換候補の選択、定型文の選択、確定キーの色。次にキーボードを出したときから変わります。")
                }
                .onChange(of: accentColor) { _, color in
                    KeyboardSettings.accentColor = color
                }
                Section {
                    Picker("広い画面での位置", selection: $wideAlignment) {
                        ForEach(KeyboardSettings.WideAlignment.allCases, id: \.self) { alignment in
                            Text(alignment.title).tag(alignment)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("広い画面での位置")
                } footer: {
                    Text("iPhone Duo の内側の画面など横に広いときは、キーボードを iPhone くらいの幅にして、ここで選んだ側に寄せます。次にキーボードを出したときから変わります。")
                }
                .onChange(of: wideAlignment) { _, alignment in
                    KeyboardSettings.wideAlignment = alignment
                }
                Section {
                    Picker("行削除フリックの感度", selection: $deleteFlickDistance) {
                        ForEach(KeyboardSettings.deleteFlickDistanceChoices, id: \.distance) { choice in
                            Text(choice.title).tag(choice.distance)
                        }
                    }
                } footer: {
                    Text("削除キーを左・上にフリックして行頭・行末まで消すとき、どれだけ指を動かしたら反応するか。鈍めにするほど、長く動かさないと反応しません。")
                }
                .onChange(of: deleteFlickDistance) { _, distance in
                    KeyboardSettings.deleteFlickDistance = distance
                }
                Section {
                    NavigationLink("単語の登録") {
                        UserDictionaryListView()
                    }
                    .accessibilityIdentifier("user-dictionary")
                    Button("変換の学習を消す", role: .destructive) {
                        isConfirmingLearningReset = true
                    }
                    .accessibilityIdentifier("learning-reset")
                    if let text = learningResetText {
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("learning-reset-status")
                    }
                } header: {
                    Text("変換")
                } footer: {
                    Text("単語の登録: よみを打つと、登録した単語が変換の候補に出ます。変換の学習: キーボードは、どの候補を選んだかを覚えて、よく選ぶ候補を先に出します。消すと、最初の並びに戻ります。")
                }
                .confirmationDialog("変換の学習を消しますか？", isPresented: $isConfirmingLearningReset, titleVisibility: .visible) {
                    Button("学習を消す", role: .destructive) {
                        LearningReset.request()
                        reloadLearningResetStatus()
                    }
                    .accessibilityIdentifier("learning-reset-confirm")
                    Button("キャンセル", role: .cancel) {}
                } message: {
                    Text("どの候補を選んだかの記録を消します。登録した単語、定型文、キーボードの設定は消えません。元に戻せません。消えるのは、次にキーボードを開いたときです。")
                }
                Section {
                    Button("データを書き出す", action: exportData)
                    Button("データを読み込む") { isImporting = true }
                    if let backupMessage {
                        Text(backupMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("データの引き継ぎ")
                } footer: {
                    Text("定型文・登録した単語・キーボードの設定を 1 つのファイルにして、「ファイル」で選んだ場所に保存します。読み込むと、まだない定型文と単語が足され、設定はファイルのものに変わります。変換の学習は入りません。")
                }
            }
            .navigationTitle("キーボード")
            .onAppear(perform: reloadLearningResetStatus)
            .fileExporter(
                isPresented: $isExporting,
                document: backupDocument,
                contentType: .json,
                defaultFilename: BackupFile.filename("keyboard")
            ) { result in
                switch result {
                case .success:
                    backupMessage = "書き出しました。"
                case .failure(let error):
                    backupMessage = "書き出せませんでした: \(error.localizedDescription)"
                }
                backupDocument = nil
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                do {
                    pendingImport = try KeyboardBackup.decode(BackupFile.read(result.get(), maxSize: KeyboardBackup.maxFileSize))
                } catch {
                    backupMessage = "読み込めませんでした: \(error.localizedDescription)"
                }
            }
            .alert(
                "データを読み込みますか？",
                isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
                presenting: pendingImport
            ) { backup in
                Button("読み込む") { applyImport(backup) }
                Button("キャンセル", role: .cancel) {}
            } message: { backup in
                Text("まだない定型文 \(backup.newSnippetCount(existing: SnippetStore.load()))件と単語 \(backup.newWordCount(existing: UserDictionaryStore.load()))件を足し、キーボードの設定をファイルのものに変えます。")
            }
        }
    }

    private func exportData() {
        do {
            backupDocument = JSONBackupDocument(data: try KeyboardBackup.current().fileData())
            isExporting = true
        } catch {
            backupMessage = "書き出せませんでした: \(error.localizedDescription)"
        }
    }

    /// The state after asking for learning to be cleared. Whether it was cleared is known only when the keyboard has Full Access
    private var learningResetText: String? {
        switch learningResetStatus {
        case .none:
            return nil
        case .pending:
            return "次にキーボードを開いたときに消えます。（フルアクセスがオフのときは、消えたかどうかをここには出せません）"
        case .done(let date):
            return "消しました（\(date.formatted(date: .numeric, time: .shortened)) に頼んだ分）。"
        }
    }

    private func reloadLearningResetStatus() {
        learningResetStatus = LearningReset.status(requested: LearningReset.requestedAt, done: LearningReset.doneAt)
    }

    private func applyImport(_ backup: KeyboardBackup) {
        let added = backup.newSnippetCount(existing: SnippetStore.load())
        let addedWords = backup.newWordCount(existing: UserDictionaryStore.load())
        backup.apply()
        // Make the screen's selection match the re-saved setting too (this only saves the same value again via onChange)
        accentColor = KeyboardSettings.accentColor
        wideAlignment = KeyboardSettings.wideAlignment
        deleteFlickDistance = KeyboardSettings.deleteFlickDistance
        backupMessage = "読み込みました（定型文 \(added)件、単語 \(addedWords)件を追加）。"
    }
}

#Preview {
    KeyboardGuideView()
}
