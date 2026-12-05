import Foundation
#if DEBUG
import os
#endif

/// A record of what the keyboard did. The keyboard extension writes it, and the app's "Keyboard log" reads it.
/// It lives in a file in the App Group, so the keyboard side can write only when Full Access is on
enum KeyboardLog {
    struct Entry: Identifiable {
        let id = UUID()
        let line: String
    }

    private static let maxLines = 2000
    #if DEBUG
    private static let debugLogger = Logger(subsystem: "com.nasa9084.capsulets", category: "KeyboardLog")
    #endif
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

    /// Append one line. Time and memory usage are added at the front
    static func add(_ message: String) {
        let line = "\(formatter.string(from: Date())) [\(memoryText())] \(message)"
        #if DEBUG
        // Also to the system log, so CI can read it from the simulator (the App Group file needs Full Access)
        debugLogger.log("KeyboardLog \(line, privacy: .public)")
        #endif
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

    /// Wait until the log being written finishes (use before terminating the keyboard)
    static func flush() {
        queue.sync {}
    }

    // MARK: - Record of whether the process was killed while displayed
    //
    // While the keyboard is shown, iOS creates a new screen while leaving the old one (controller) in place,
    // so judging by "did the previous screen end" makes it look as if even a process was killed within the same process (a false alarm in an earlier version).
    // So write a "this process is displayed" marker only while the keyboard is shown, and erase it once all are closed.
    // If, when a new process starts, another process's marker is left, that process ended while displayed (was killed).
    // iOS ending a process after closing is normal, so that is not reported

    /// This process's marker (differs per process)
    private static let processToken = "\(ProcessInfo.processInfo.processIdentifier)-\(UUID().uuidString.prefix(8))"
    private static let visibleKey = "keyboard.log.visibleProcess"
    private static var processChecked = false

    /// Call when the keyboard is loaded. If this is the first in this process, check whether the previous process ended while displayed
    static func sessionStarted() {
        guard !processChecked else { return }
        processChecked = true
        let defaults = AppGroup.defaults
        // Do not use markers from earlier versions
        defaults.removeObject(forKey: sessionKey)
        add("新しいプロセスで起動")
        if let previous = defaults.string(forKey: visibleKey), previous != processToken {
            add("⚠️ 前のキーボードのプロセスは、表示している間に終わっていた（メモリ不足などで iOS に止められた可能性）")
        }
        defaults.removeObject(forKey: visibleKey)
    }

    /// Call when the keyboard is shown
    static func keyboardShown() {
        AppGroup.defaults.set(processToken, forKey: visibleKey)
    }

    /// Call when the keyboard is closed or terminated. When no keyboard is displayed anymore, erase the marker
    static func sessionEnded(visibleCount: Int = 0) {
        guard visibleCount == 0 else { return }
        AppGroup.defaults.removeObject(forKey: visibleKey)
    }

    /// Newest first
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

    /// Current memory usage (MB). iOS kills a keyboard extension once it exceeds a few tens of MB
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
