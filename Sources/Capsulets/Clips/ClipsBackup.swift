import Foundation

/// Turn the clip notebook into a single JSON file (same shape as the import via capsulets://import/clips, ClipsStore.Export)
enum ClipsBackup {
    static let currentVersion = 1
    /// Maximum size of a file to import
    static let maxFileSize = 20 * 1024 * 1024
    static let maxClips = 5000

    static func fileData(clips: [Clip]) throws -> Data {
        try BackupFile.encoder().encode(ClipsStore.Export(version: currentVersion, clips: clips))
    }

    /// Validate the imported file. Files are kept outside (in the cloud, for example), so do not save strange values
    static func decode(_ data: Data) throws -> ClipsStore.Export {
        let notBackup = BackupFile.ReadError.notBackup("クリップ帳")
        guard let export = try? ClipsStore.decodeExport(data), export.version >= 1 else { throw notBackup }
        guard export.version <= currentVersion else { throw BackupFile.ReadError.newerVersion }
        guard export.clips.count <= maxClips else { throw notBackup }
        guard export.clips.allSatisfy({
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.text.count <= ClipLogic.maxTextLength
        }) else { throw notBackup }
        // If two clips have the same ID, the screen cannot handle them correctly
        guard Set(export.clips.map(\.id)).count == export.clips.count else { throw notBackup }
        var result = export
        result.version = currentVersion
        return result
    }

    /// The description shown in the confirmation before importing
    static func summary(_ export: ClipsStore.Export) -> String {
        "クリップ\(export.clips.count)件"
    }
}
