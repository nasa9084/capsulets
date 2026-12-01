import Foundation

/// ごはんくじのデータ（候補・プリセット・並び順）を 1 つの JSON ファイルにする。
/// 中身の形は、旧アプリからの移行（capsulets://import/fortuneMeal）と同じ FortuneMealStore.Export
enum FortuneMealBackup {
    static let currentVersion = 1
    /// 読み込むファイルの大きさの上限
    static let maxFileSize = 5 * 1024 * 1024
    static let maxMeals = 5000
    static let maxPresets = 500
    /// 名前・お店・メモ 1 つあたりの文字数の上限
    static let maxTextLength = 10000

    static func fileData(meals: [Meal], presets: [Preset], sortOrder: String?) throws -> Data {
        let export = FortuneMealStore.Export(version: currentVersion, meals: meals, presets: presets, sortOrder: sortOrder)
        return try BackupFile.encoder().encode(export)
    }

    /// 読み込んだファイルを確かめて、保存してよい形にする。
    /// ファイルは外（クラウドなど）に置かれるので、壊れたり書き換えられたりしていても、おかしな値を保存しないようにする
    static func decode(_ data: Data) throws -> FortuneMealStore.Export {
        let notBackup = BackupFile.ReadError.notBackup("ごはんくじ")
        guard let export = try? FortuneMealStore.decodeExport(data), export.version >= 1 else { throw notBackup }
        guard export.version <= currentVersion else { throw BackupFile.ReadError.newerVersion }
        guard export.meals.count <= maxMeals, export.presets.count <= maxPresets else { throw notBackup }

        func isShort(_ text: String?) -> Bool { (text?.count ?? 0) <= maxTextLength }
        guard export.meals.allSatisfy({ isShort($0.name) && isShort($0.place) && isShort($0.memo) }),
              export.presets.allSatisfy({ isShort($0.name) && $0.mealIDs.count <= maxMeals })
        else { throw notBackup }
        // 同じ ID の候補が 2 つあると、画面で正しく扱えない
        let mealIDs = Set(export.meals.map(\.id))
        guard mealIDs.count == export.meals.count, Set(export.presets.map(\.id)).count == export.presets.count else {
            throw notBackup
        }

        var result = export
        result.version = currentVersion
        // ない候補を指しているプリセットの項目は外す
        result.presets = export.presets.map { preset in
            var preset = preset
            preset.mealIDs = preset.mealIDs.intersection(mealIDs)
            return preset
        }
        // 知らない並び順は読み込まない（今の並び順のままにする）
        if let sortOrder = export.sortOrder, SortOrder(rawValue: sortOrder) == nil {
            result.sortOrder = nil
        }
        return result
    }

    /// 読み込む前の確認に出す説明
    static func summary(_ export: FortuneMealStore.Export) -> String {
        "候補\(export.meals.count)件、プリセット\(export.presets.count)件"
    }
}
