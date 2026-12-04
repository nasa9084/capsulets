import Foundation
import SwiftUI

/// Keyboard settings (changed in the app and read by the keyboard extension; App Group UserDefaults)
enum KeyboardSettings {
    private static let storage = CapsuletStorage(prefix: "keyboard")
    private static let deleteFlickDistanceKey = "deleteFlickDistance"

    /// The choices for the finger movement distance (pt) that counts as the delete key's line-delete flick
    static let deleteFlickDistanceChoices: [(title: String, distance: Double)] = [
        ("敏感", 16),
        ("ふつう", 32),
        ("鈍め", 48),
        ("かなり鈍め", 64),
    ]
    static let defaultDeleteFlickDistance: Double = 32

    // MARK: - Colors

    private static let accentColorKey = "accentColor"

    /// The choices of colors used for flick display, candidate selection, and the confirm key. Values are hex RGB
    static let accentColorChoices: [(title: String, hex: String)] = [
        ("青", "3478F6"),
        ("水色", "32ADE6"),
        ("緑", "34C759"),
        ("オレンジ", "FF9500"),
        ("赤", "FF3B30"),
        ("ピンク", "FF2D55"),
        ("紫", "AF52DE"),
        ("グレー", "8E8E93"),
    ]
    static let defaultAccentColor = "3478F6"

    // MARK: - Position on wide screens

    private static let wideAlignmentKey = "wideAlignment"

    /// Where to place the keyboard when the screen is wide, such as the inner screen of the iPhone Duo
    enum WideAlignment: String, CaseIterable {
        case leading, center, trailing

        var title: String {
            switch self {
            case .leading: "左"
            case .center: "中央"
            case .trailing: "右"
            }
        }

        var alignment: Alignment {
            switch self {
            case .leading: .leading
            case .center: .center
            case .trailing: .trailing
            }
        }
    }

    static var wideAlignment: WideAlignment {
        get { storage.string(wideAlignmentKey).flatMap(WideAlignment.init(rawValue:)) ?? .center }
        set { storage.set(newValue.rawValue, wideAlignmentKey) }
    }

    static var accentColor: String {
        get { storage.string(accentColorKey) ?? defaultAccentColor }
        set { storage.set(newValue, accentColorKey) }
    }

    static var deleteFlickDistance: Double {
        get {
            let value = storage.defaults.double(forKey: storage.key(deleteFlickDistanceKey))
            return value > 0 ? value : defaultDeleteFlickDistance
        }
        set {
            storage.defaults.set(newValue, forKey: storage.key(deleteFlickDistanceKey))
        }
    }
}

extension Color {
    /// Build from a hex RGB ("3478F6")
    init(hex: String) {
        let value = UInt32(hex, radix: 16) ?? 0x3478F6
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
