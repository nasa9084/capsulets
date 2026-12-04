import Foundation

/// Turn the Gohan Kuji data (candidates, presets, sort order) into a single JSON file.
/// The shape of the content is the same as the migration from the old app (capsulets://import/fortuneMeal), FortuneMealStore.Export
enum FortuneMealBackup {
    static let currentVersion = 1
    /// Maximum size of a file to import
    static let maxFileSize = 5 * 1024 * 1024
    static let maxMeals = 5000
    static let maxPresets = 500
    /// Maximum number of characters per name, shop, or memo
    static let maxTextLength = 10000

    static func fileData(meals: [Meal], presets: [Preset], sortOrder: String?) throws -> Data {
        let export = FortuneMealStore.Export(version: currentVersion, meals: meals, presets: presets, sortOrder: sortOrder)
        return try BackupFile.encoder().encode(export)
    }

    /// Validate the imported file and turn it into a form that is safe to save.
    /// Files are kept outside (in the cloud, for example), so even if one is corrupted or tampered with, do not save strange values
    static func decode(_ data: Data) throws -> FortuneMealStore.Export {
        let notBackup = BackupFile.ReadError.notBackup("ごはんくじ")
        guard let export = try? FortuneMealStore.decodeExport(data), export.version >= 1 else { throw notBackup }
        guard export.version <= currentVersion else { throw BackupFile.ReadError.newerVersion }
        guard export.meals.count <= maxMeals, export.presets.count <= maxPresets else { throw notBackup }

        func isShort(_ text: String?) -> Bool { (text?.count ?? 0) <= maxTextLength }
        guard export.meals.allSatisfy({ isShort($0.name) && isShort($0.place) && isShort($0.memo) }),
              export.presets.allSatisfy({ isShort($0.name) && $0.mealIDs.count <= maxMeals })
        else { throw notBackup }
        // If two candidates have the same ID, the screen cannot handle them correctly
        let mealIDs = Set(export.meals.map(\.id))
        guard mealIDs.count == export.meals.count, Set(export.presets.map(\.id)).count == export.presets.count else {
            throw notBackup
        }

        var result = export
        result.version = currentVersion
        // Drop preset entries that point to candidates that do not exist
        result.presets = export.presets.map { preset in
            var preset = preset
            preset.mealIDs = preset.mealIDs.intersection(mealIDs)
            return preset
        }
        // Do not import an unknown sort order (keep the current sort order)
        if let sortOrder = export.sortOrder, SortOrder(rawValue: sortOrder) == nil {
            result.sortOrder = nil
        }
        return result
    }

    /// The description shown in the confirmation before importing
    static func summary(_ export: FortuneMealStore.Export) -> String {
        "候補\(export.meals.count)件、プリセット\(export.presets.count)件"
    }
}
