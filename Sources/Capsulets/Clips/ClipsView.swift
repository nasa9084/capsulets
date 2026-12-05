import SwiftUI
import UniformTypeIdentifiers

/// The clip notebook. Clips are only saved when the user presses the paste button (no clipboard monitoring)
struct ClipsView: View {
    @State private var clips: [Clip] = []
    @State private var query = ""
    @State private var toast: String?
    @State private var toastTask: Task<Void, Never>?
    @State private var copyCount = 0
    @Environment(\.scenePhase) private var scenePhase
    // Exporting and importing data
    @State private var backupDocument: JSONBackupDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var pendingImport: ClipsStore.Export?
    @State private var backupMessage: String?

    private var visibleClips: [Clip] { ClipLogic.search(clips, query: query) }
    private var pinnedClips: [Clip] { ClipLogic.pinned(visibleClips) }
    private var recentClips: [Clip] { ClipLogic.unpinned(visibleClips) }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("クリップ帳")
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "検索")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("データを書き出す", systemImage: "square.and.arrow.up", action: exportData)
                            Button("データを読み込む", systemImage: "square.and.arrow.down") { isImporting = true }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                        .accessibilityIdentifier("clip-backup")
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    PasteButton(supportedContentTypes: [.plainText, .url]) { providers in
                        Task { await savePasted(providers) }
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .accessibilityIdentifier("clip-paste")
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(.bar)
                }
                .overlay(alignment: .bottom) { toastView }
        }
        .onAppear(perform: reload)
        // A Shortcuts run may have changed the data while the app was in the background
        .onChange(of: scenePhase) {
            if scenePhase == .active { reload() }
        }
        .sensoryFeedback(.success, trigger: copyCount)
        .fileExporter(
            isPresented: $isExporting,
            document: backupDocument,
            contentType: .json,
            defaultFilename: BackupFile.filename("clips")
        ) { result in
            if case .failure(let error) = result {
                backupMessage = "書き出せませんでした: \(error.localizedDescription)"
            }
            backupDocument = nil
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                pendingImport = try ClipsBackup.decode(BackupFile.read(result.get(), maxSize: ClipsBackup.maxFileSize))
            } catch {
                backupMessage = "読み込めませんでした: \(error.localizedDescription)"
            }
        }
        .alert(
            "データを読み込みますか？",
            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
            presenting: pendingImport
        ) { export in
            Button("読み込む", role: .destructive) { applyImport(export) }
            Button("キャンセル", role: .cancel) {}
        } message: { export in
            Text("\(ClipsBackup.summary(export))を読み込みます。今のクリップは置き換わります。")
        }
        .alert(
            "クリップ帳のデータ",
            isPresented: Binding(get: { backupMessage != nil }, set: { if !$0 { backupMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(backupMessage ?? "")
        }
    }

    // MARK: - Parts

    @ViewBuilder
    private var content: some View {
        if clips.isEmpty {
            ContentUnavailableView {
                Label("クリップがありません", systemImage: "doc.on.clipboard")
            } description: {
                Text("コピーしたテキストやURLを、下の「ペースト」ボタンでここに保存できます。ショートカットの「クリップ帳に保存」からも保存できます。")
            }
        } else if visibleClips.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            List {
                if !pinnedClips.isEmpty {
                    Section("固定済み") {
                        ForEach(pinnedClips) { row($0) }
                    }
                }
                if !recentClips.isEmpty {
                    Section {
                        ForEach(recentClips) { row($0) }
                    } header: {
                        if !pinnedClips.isEmpty { Text("最近") }
                    }
                }
            }
        }
    }

    private func row(_ clip: Clip) -> some View {
        Button {
            copy(clip)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(clip.text)
                    .lineLimit(4)
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(.primary)
                HStack(spacing: 4) {
                    if clip.pinned {
                        Image(systemName: "pin.fill")
                    }
                    Text(clip.createdAt, format: .dateTime.year().month().day().hour().minute())
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("clip-\(clip.text)")
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                delete(clip)
            } label: {
                Label("削除", systemImage: "trash")
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                togglePin(clip)
            } label: {
                Label(clip.pinned ? "固定を外す" : "固定", systemImage: clip.pinned ? "pin.slash" : "pin")
            }
            .tint(.orange)
        }
        .contextMenu {
            Button("コピー", systemImage: "doc.on.doc") { copy(clip) }
            Button(clip.pinned ? "固定を外す" : "固定", systemImage: clip.pinned ? "pin.slash" : "pin") { togglePin(clip) }
            Button("削除", systemImage: "trash", role: .destructive) { delete(clip) }
        }
    }

    @ViewBuilder
    private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.thinMaterial, in: Capsule())
                .padding(.bottom, 90)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityIdentifier("clip-toast")
        }
    }

    // MARK: - Actions

    private func reload() {
        clips = ClipsStore.load()
    }

    private func copy(_ clip: Clip) {
        UIPasteboard.general.string = clip.text
        copyCount += 1
        showToast("コピーしました")
    }

    private func togglePin(_ clip: Clip) {
        clips = ClipsStore.setPinned(!clip.pinned, id: clip.id)
    }

    private func delete(_ clip: Clip) {
        clips = ClipsStore.delete(id: clip.id)
    }

    /// Show a short message for about two seconds
    private func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.snappy) { toast = message }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            withAnimation(.snappy) { toast = nil }
        }
    }

    private func savePasted(_ providers: [NSItemProvider]) async {
        guard let text = await ClipsPasteboard.text(from: providers), ClipLogic.normalized(text) != nil else {
            showToast("保存できるテキストがありません")
            return
        }
        // Reads the saved data first, so changes made by Shortcuts in the meantime are kept
        clips = ClipsStore.add(text)
        showToast("保存しました")
    }

    private func exportData() {
        do {
            backupDocument = JSONBackupDocument(data: try ClipsBackup.fileData(clips: ClipsStore.load()))
            isExporting = true
        } catch {
            backupMessage = "書き出せませんでした: \(error.localizedDescription)"
        }
    }

    private func applyImport(_ export: ClipsStore.Export) {
        ClipsStore.applyExport(export)
        reload()
        backupMessage = "読み込みました（\(ClipsBackup.summary(export))）。"
    }
}

/// Read text out of what the paste button hands over
enum ClipsPasteboard {
    /// Plain text first. A web URL (without text) is stored as its string. Images and files are ignored
    static func text(from providers: [NSItemProvider]) async -> String? {
        for provider in providers {
            if provider.canLoadObject(ofClass: String.self), let string = await loadString(provider) {
                return string
            }
            if provider.canLoadObject(ofClass: URL.self), let url = await loadURL(provider), !url.isFileURL {
                return url.absoluteString
            }
        }
        return nil
    }

    private static func loadString(_ provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: String.self) { string, _ in
                continuation.resume(returning: string)
            }
        }
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }
}

#Preview {
    ClipsView()
}
