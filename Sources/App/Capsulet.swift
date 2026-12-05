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
/// With only one capsulet, RootView shows it without a tab bar (now there are two, so the tab bar is shown).
/// Which ones to include can be decided at build time for each app (target) with CAPSULETS_LITE (see project.yml).
/// The keyboard and Ashiato moved to their own repositories (nasa9084/kanaria, nasa9084/wherebook)
enum CapsuletRegistry {
    #if CAPSULETS_LITE
    /// The App Store candidate (CapsuletsLite)
    static let all: [Capsulet] = [fortuneMeal, clips]
    #else
    /// The Capsulets distributed via SideStore
    static let all: [Capsulet] = [fortuneMeal, clips]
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

    private static let clips = Capsulet(
        id: "clips",
        title: "クリップ帳",
        systemImage: "doc.on.clipboard",
        importer: CapsuletImporter(
            describe: { data in
                "クリップ\(try ClipsStore.decodeExport(data).clips.count)件"
            },
            apply: { data in
                ClipsStore.applyExport(try ClipsStore.decodeExport(data))
            }
        )
    ) {
        ClipsView()
    }
}
