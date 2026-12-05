import SwiftUI

/// An app for testing the app's own screens (not distributed).
/// It shows the same screens as Capsulets.app, with a test App Group
@main
struct AppTestHostApp: App {
    private let environment = ProcessInfo.processInfo.environment

    init() {
        // Before building the screen, delete the data saved by the previous test and put in the data the UI test passed
        AppTestSetup.apply(ProcessInfo.processInfo.environment)
    }

    var body: some Scene {
        WindowGroup {
            // CAPSULET: the id of the capsulet to show (shows nothing for unit tests)
            if let id = environment["CAPSULET"], let capsulet = CapsuletRegistry.capsulet(id: id) {
                capsulet.makeView()
            } else {
                Text("AppTestHost")
            }
        }
    }
}

/// Settings passed from the UI test at launch (environment variables)
enum AppTestSetup {
    static func apply(_ environment: [String: String]) {
        // When KEEP_DATA=1, keep what was saved by the previous launch (to check that it was saved)
        if environment["KEEP_DATA"] != "1" {
            let defaults = AppGroup.defaults
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("fortuneMeal.") || key.hasPrefix("clips.") {
                defaults.removeObject(forKey: key)
            }
            // CLIPS_SEED: a JSON array like [{"text":"a","pinned":true},{"text":"b"}], newest first. Put into the clip notebook at launch
            if let json = environment["CLIPS_SEED"], let seed = try? JSONDecoder().decode([ClipSeed].self, from: Data(json.utf8)) {
                let now = Date()
                ClipsStore.save(seed.enumerated().map { index, item in
                    Clip(text: item.text, createdAt: now.addingTimeInterval(-Double(index) * 60), pinned: item.pinned ?? false)
                })
            }
        }
    }

    private struct ClipSeed: Decodable {
        var text: String
        var pinned: Bool?
    }
}
