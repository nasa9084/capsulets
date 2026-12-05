import Foundation

/// Storage of the capsulets. The SideStore Capsulets app keeps its data in an App Group (all capsulets use one App Group;
/// the data stays there even though the app no longer has extensions).
/// An app without an App Group (built with NO_APP_GROUP, such as CapsuletsLite) uses the UserDefaults inside the app
enum AppGroup {
    static let baseBundleID = "com.nasa9084.capsulets"
    /// The suffix of an extension's Bundle ID (stripped to get back to the main app's Bundle ID).
    /// Capsulets has no extensions any more; the former keyboard (".Keyboard") and widget (".Widgets") suffixes are kept
    /// so the App Group ID logic stays unchanged. The comparison is case-sensitive
    static let extensionBundleSuffixes = [".Keyboard", ".Widgets"]

    /// SideStore re-signs with the Team ID appended to the Bundle ID and the App Group ID.
    /// (Example: com.nasa9084.capsulets.ABCDE12345 / group.com.nasa9084.capsulets.ABCDE12345)
    /// Building the App Group ID from the running Bundle ID gives a match in either environment.
    static var id: String {
        groupID(forBundleID: Bundle.main.bundleIdentifier ?? baseBundleID)
    }

    /// Build the App Group ID from a Bundle ID (for an extension's Bundle ID, strip the suffix to get the main app's).
    /// The suffix comparison is case-sensitive
    static func groupID(forBundleID bundleID: String) -> String {
        var id = bundleID
        for suffix in extensionBundleSuffixes where id.hasSuffix(suffix) {
            id.removeLast(suffix.count)
            break
        }
        return "group." + id
    }

    static var defaults: UserDefaults {
        #if NO_APP_GROUP
        // There is no extension to share with, so no App Group is attached
        return .standard
        #else
        return UserDefaults(suiteName: id) ?? .standard
        #endif
    }
}

/// Prefix keys per capsulet so names do not collide within the same UserDefaults
struct CapsuletStorage {
    let prefix: String

    var defaults: UserDefaults { AppGroup.defaults }

    func key(_ name: String) -> String { "\(prefix).\(name)" }

    func string(_ name: String) -> String? { defaults.string(forKey: key(name)) }
    func set(_ value: String?, _ name: String) { defaults.set(value, forKey: key(name)) }

    func decode<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        guard let data = defaults.data(forKey: key(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func encode<T: Encodable>(_ value: T, _ name: String) {
        if let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key(name))
        }
    }
}
