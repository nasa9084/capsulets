import SwiftUI

/// 1つのサブアプリ。タブに出す名前とアイコン、中身の画面を持つ
struct Capsulet: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    /// `capsulets://import/<id>?data=...` で外からデータを読み込めるようにするなら指定する
    let importer: CapsuletImporter?
    /// アプリの起動時に動かすもの（iOS に裏で起こされたときも含む）
    let onLaunch: (@MainActor () -> Void)?
    let makeView: @MainActor () -> AnyView

    init<Content: View>(
        id: String,
        title: String,
        systemImage: String,
        importer: CapsuletImporter? = nil,
        onLaunch: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping @MainActor () -> Content
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.importer = importer
        self.onLaunch = onLaunch
        self.makeView = { AnyView(content()) }
    }
}

/// 外から渡されたデータの読み込み方
struct CapsuletImporter {
    /// 読み込む前の確認ダイアログに出す説明（「候補12件、プリセット3件」など）。読めないデータなら throw する
    let describe: (Data) throws -> String
    /// 実際に保存する
    let apply: (Data) throws -> Void
}

/// タブに並べる capsulet の一覧。新しいサブアプリはここに足す。
/// どれを並べるかはアプリ（ターゲット）ごとにビルドのときに決める。並べない capsulet のコードは、そのアプリには入らない
/// （位置情報の許可やキーボードの拡張機能も、それを並べるアプリにだけ付ける。project.yml を参照）
enum CapsuletRegistry {
    #if CAPSULETS_LITE
    /// キーボードと足あとを別のアプリに分けたあとの Capsulets（小さな道具をまとめたアプリ）
    static let all: [Capsulet] = [fortuneMeal]
    #else
    /// 今 SideStore で配っている Capsulets（すべて入り）
    static let all: [Capsulet] = [fortuneMeal, keyboard, locationLog]
    #endif

    static func capsulet(id: String) -> Capsulet? {
        all.first { $0.id == id }
    }

    private static let fortuneMeal = Capsulet(
        id: "fortuneMeal",
        title: "ごはんくじ",
        systemImage: "fork.knife",
        importer: CapsuletImporter(
            describe: { data in
                let export = try FortuneMealStore.decodeExport(data)
                return "候補\(export.meals.count)件、プリセット\(export.presets.count)件"
            },
            apply: { data in
                FortuneMealStore.applyExport(try FortuneMealStore.decodeExport(data))
            }
        )
    ) {
        FortuneMealView()
    }

    #if !CAPSULETS_LITE
    private static let keyboard = Capsulet(id: "keyboard", title: "キーボード", systemImage: "keyboard") {
        KeyboardGuideView()
    }

    private static let locationLog = Capsulet(
        id: "locationLog",
        title: "足あと",
        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
        // 位置の記録を再開する。iOS が位置の通知のために裏で起動したときも、ここを通る
        onLaunch: { LocationRecorder.shared.start() }
    ) {
        LocationLogView()
    }
    #endif
}
