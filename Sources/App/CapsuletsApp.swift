import SwiftUI

@main
struct CapsuletsApp: App {
    init() {
        // What to run at launch (such as resuming Ashiato's location recording). This path is also taken when iOS launches the app in the background for a location notification
        for capsulet in CapsuletRegistry.all {
            capsulet.onLaunch?()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Switch capsulets with the tabs at the bottom of the screen
struct RootView: View {
    /// Open the capsulet that was last open next time too
    @AppStorage("app.selectedCapsulet") private var selection = CapsuletRegistry.all.first?.id ?? ""
    /// A marker used to rebuild the screen of the capsulet whose data was imported, so it reads the re-saved content
    @State private var reloadTokens: [String: UUID] = [:]
    @State private var pendingImport: PendingImport?
    @State private var importError: String?

    var body: some View {
        content
        .onOpenURL(perform: handle)
        .alert(
            "データを読み込みますか？",
            isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
            presenting: pendingImport
        ) { pending in
            Button("読み込む", role: .destructive) { apply(pending) }
            Button("キャンセル", role: .cancel) {}
        } message: { pending in
            Text("「\(pending.capsulet.title)」に\(pending.summary)を読み込みます。今のデータは置き換わります。")
        }
        .alert(
            "読み込めませんでした",
            isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(importError ?? "")
        }
    }

    /// In an app with only one capsulet, show just that screen without tabs
    @ViewBuilder
    private var content: some View {
        if CapsuletRegistry.all.count == 1, let only = CapsuletRegistry.all.first {
            only.makeView()
                .id(reloadTokens[only.id])
        } else {
            TabView(selection: $selection) {
                ForEach(CapsuletRegistry.all) { capsulet in
                    capsulet.makeView()
                        .id(reloadTokens[capsulet.id])
                        .tabItem { Label(capsulet.title, systemImage: capsulet.systemImage) }
                        .tag(capsulet.id)
                }
            }
        }
    }

    /// `capsulets://import/<capsulet id>?data=<base64url JSON>`
    private func handle(_ url: URL) {
        guard url.scheme == "capsulets", url.host() == "import" else { return }
        let id = url.lastPathComponent
        guard let capsulet = CapsuletRegistry.capsulet(id: id), let importer = capsulet.importer else {
            importError = "読み込み先（\(id)）が見つかりません。"
            return
        }
        guard
            let encoded = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "data" })?.value,
            let data = Data(base64URLEncoded: encoded)
        else {
            importError = "データが壊れています。"
            return
        }
        do {
            let summary = try importer.describe(data)
            selection = capsulet.id
            pendingImport = PendingImport(capsulet: capsulet, data: data, summary: summary)
        } catch {
            importError = "データの形式が違います。"
        }
    }

    private func apply(_ pending: PendingImport) {
        do {
            try pending.capsulet.importer?.apply(pending.data)
            reloadTokens[pending.capsulet.id] = UUID()
        } catch {
            importError = "保存に失敗しました。"
        }
    }
}

struct PendingImport {
    let capsulet: Capsulet
    let data: Data
    let summary: String
}

extension Data {
    /// Read URL-safe base64 (`+` → `-`, `/` → `_`, no `=`)
    init?(base64URLEncoded string: String) {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}

#Preview {
    RootView()
}
