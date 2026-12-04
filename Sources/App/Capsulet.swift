import SwiftUI

/// One sub-app. It has the name and icon shown in the tab, and the screen for its content
struct Capsulet: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    /// Specify this if data can be imported from outside with `capsulets://import/<id>?data=...`
    let importer: CapsuletImporter?
    /// What to run when the app launches (including when iOS wakes it in the background)
    let onLaunch: (@MainActor () -> Void)?
    let makeView: @MainActor () -> AnyView

    init<Content: View>(
        id: String,
        title: String,
        systemImage: String,
        importer: CapsuletImporter? = nil,
        onLaunch: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping @MainActor () -> Content
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.importer = importer
        self.onLaunch = onLaunch
        self.makeView = { AnyView(content()) }
    }
}

/// How to read data handed in from outside
struct CapsuletImporter {
    /// The description shown in the confirmation dialog before importing ("12 candidates, 3 presets" and so on). Throws if the data cannot be read
    let describe: (Data) throws -> String
    /// Actually save it
    let apply: (Data) throws -> Void
}

/// The list of capsulets laid out in the tabs. Add new sub-apps here.
/// Which ones to include is decided at build time for each app (target). The code of capsulets that are not included does not go into that app
/// (the location permission and the keyboard extension are also attached only to the app that includes them. See project.yml)
enum CapsuletRegistry {
    #if CAPSULETS_LITE
    /// Capsulets after splitting the keyboard and Ashiato into separate apps (the app that gathers small utilities)
    static let all: [Capsulet] = [fortuneMeal]
    #else
    /// The Capsulets currently distributed via SideStore (everything included)
    static let all: [Capsulet] = [fortuneMeal, keyboard, locationLog]
    #endif

    static func capsulet(id: String) -> Capsulet? {
        all.first { $0.id == id }
    }

    private static let fortuneMeal = Capsulet(
        id: "fortuneMeal",
        title: "ごはんくじ",
        systemImage: "fork.knife",
        importer: CapsuletImporter(
            describe: { data in
                let export = try FortuneMealStore.decodeExport(data)
                return "候補\(export.meals.count)件、プリセット\(export.presets.count)件"
            },
            apply: { data in
                FortuneMealStore.applyExport(try FortuneMealStore.decodeExport(data))
            }
        )
    ) {
        FortuneMealView()
    }

    #if !CAPSULETS_LITE
    private static let keyboard = Capsulet(id: "keyboard", title: "キーボード", systemImage: "keyboard") {
        KeyboardGuideView()
    }

    private static let locationLog = Capsulet(
        id: "locationLog",
        title: "足あと",
        systemImage: "point.topleft.down.to.point.bottomright.curvepath",
        // Resume location recording. This path is also taken when iOS launches the app in the background for a location notification
        onLaunch: { LocationRecorder.shared.start() }
    ) {
        LocationLogView()
    }
    #endif
}
