import SwiftUI
import UniformTypeIdentifiers

/// データを 1 つの JSON ファイルに書き出す・読み込むための共通の部品（ごはんくじ・キーボード）。
/// 別のアプリへデータを引き継ぐときに使う（アプリが違うと、互いの保存先は読めないため）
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

    /// 「ファイル」で選んだファイルを読む。大きすぎるファイルは、読む前に断る（メモリを使い切って落ちないように）
    static func read(_ url: URL, maxSize: Int) throws -> Data {
        // 「ファイル」で選んだ、アプリの外にあるファイルを読むための手続き
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maxSize else { throw ReadError.tooLarge }
        let data = try Data(contentsOf: url)
        // 大きさを取れなかったときのために、読んだあとにも確かめる
        guard data.count <= maxSize else { throw ReadError.tooLarge }
        return data
    }

    /// 書き出すファイルの名前（例: capsulets-keyboard-2026-12-01.json）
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

/// 「ファイル」に JSON を書き出すための入れ物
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
