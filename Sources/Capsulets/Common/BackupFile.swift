import SwiftUI
import UniformTypeIdentifiers

/// Common building blocks for writing data out to, and reading it from, a single JSON file (Gohan Kuji and the keyboard).
/// Used when carrying data over to another app (different apps cannot read each other's storage)
enum BackupFile {
    enum ReadError: LocalizedError {
        case tooLarge
        case notBackup(String)
        case newerVersion

        var errorDescription: String? {
            switch self {
            case .tooLarge: "ファイルが大きすぎます。"
            case .notBackup(let what): "\(what)のバックアップとして読めないファイルです。"
            case .newerVersion: "新しい版のアプリで書き出したファイルです。アプリを更新してから読み込んでください。"
            }
        }
    }

    /// Read a file chosen in "Files". Files that are too large are rejected before reading (so the app does not run out of memory and crash)
    static func read(_ url: URL, maxSize: Int) throws -> Data {
        // The procedure for reading a file outside the app that was chosen in "Files"
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxSize else { throw ReadError.tooLarge }
        let data = try Data(contentsOf: url)
        // In case the size could not be obtained, check again after reading
        guard data.count <= maxSize else { throw ReadError.tooLarge }
        return data
    }

    /// The name of the exported file (example: capsulets-keyboard-2026-12-01.json)
    static func filename(_ name: String, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "capsulets-\(name)-\(formatter.string(from: date)).json"
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}

/// A container for exporting JSON to "Files"
struct JSONBackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]

    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
