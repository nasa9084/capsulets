import Foundation

/// キーボードの動きの記録。キーボード拡張機能が書き、アプリの「キーボードのログ」で読む。
/// App Group のファイルに置くので、キーボード側はフルアクセスがオンのときだけ書ける
enum KeyboardLog {
    struct Entry: Identifiable {
        let id = UUID()
        let line: String
    }

    private static let maxLines = 2000
    private static let queue = DispatchQueue(label: "com.nasa9084.capsulets.keyboard-log")
    private static let sessionKey = "keyboard.log.sessionOpen"

    private static var fileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id)?
            .appendingPathComponent("keyboard-log.txt")
    }

    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ja_JP")
        formatter.dateFormat = "MM/dd HH:mm:ss.SSS"
        return formatter
    }()

    /// 1 行書き足す。時刻とメモリ使用量を先頭に付ける
    static func add(_ message: String) {
        let line = "\(formatter.string(from: Date())) [\(memoryText())] \(message)"
        queue.async {
            guard let url = fileURL else { return }
            var lines = (try? String(contentsOf: url, encoding: .utf8))?
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map(String.init) ?? []
            lines.append(line)
            if lines.count > maxLines {
                lines.removeFirst(lines.count - maxLines)
            }
            try? (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// 書きかけのログを書き終えるまで待つ（キーボードを終了する前に使う）
    static func flush() {
        queue.sync {}
    }

    // MARK: - プロセスが表示中に止められたかの記録
    //
    // iOS は、キーボードを表示している間に古い画面（コントローラー）を残したまま新しい画面を作るので、
    // 「前の画面が終わったか」では、同じプロセスの中でも止められたように見えてしまう（以前の版の誤報）。
    // そこで、キーボードを表示している間だけ「このプロセスが表示中」という印を書き、すべて閉じたら消す。
    // 新しいプロセスが起動したときに、ほかのプロセスの印が残っていたら、そのプロセスは表示中に終わった（止められた）。
    // 閉じたあとに iOS がプロセスを終わらせるのはふつうのことなので、それは知らせない

    /// このプロセスの印（プロセスごとに変わる）
    private static let processToken = "\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString.prefix(8))"
    private static let visibleKey = "keyboard.log.visibleProcess"
    private static var processChecked = false

    /// キーボードを読み込んだときに呼ぶ。このプロセスで初めてなら、前のプロセスが表示中に終わっていないかを見る
    static func sessionStarted() {
        guard !processChecked else { return }
        processChecked = true
        let defaults = AppGroup.defaults
        // 以前の版の印は使わない
        defaults.removeObject(forKey: sessionKey)
        add("新しいプロセスで起動")
        if let previous = defaults.string(forKey: visibleKey), previous != processToken {
            add("⚠️ 前のキーボードのプロセスは、表示している間に終わっていた（メモリ不足などで iOS に止められた可能性）")
        }
        defaults.removeObject(forKey: visibleKey)
    }

    /// キーボードを表示したときに呼ぶ
    static func keyboardShown() {
        AppGroup.defaults.set(processToken, forKey: visibleKey)
    }

    /// キーボードを閉じたとき・終了するときに呼ぶ。表示中のキーボードがなくなったら、印を消す
    static func sessionEnded(visibleCount: Int = 0) {
        guard visibleCount == 0 else { return }
        AppGroup.defaults.removeObject(forKey: visibleKey)
    }

    /// 新しい順
    static func load() -> [Entry] {
        guard let url = fileURL, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").reversed().map { Entry(line: String($0)) }
    }

    static func text() -> String {
        guard let url = fileURL else { return "" }
        return (try? String(contentsOf: url, encoding: .utf8)) ?? ""
    }

    static func clear() {
        queue.sync {
            guard let url = fileURL else { return }
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// 今のメモリ使用量（MB）。キーボード拡張機能は数十 MB を超えると iOS に止められる
    static func memoryText() -> String {
        guard let mb = memoryMB() else { return "?MB" }
        return String(format: "%.0fMB", mb)
    }

    static func memoryMB() -> Double? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return Double(info.phys_footprint) / 1_048_576
    }
}
