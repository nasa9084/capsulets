import XCTest
@testable import AppTestHost

/// Gohan Kuji data and shop links
final class FortuneMealTests: XCTestCase {
    override func tearDown() {
        let defaults = AppGroup.defaults
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("fortuneMeal.") {
            defaults.removeObject(forKey: key)
        }
    }

    func testLinkOpensAsIs() {
        let meal = Meal(name: "ラーメン", place: " https://maps.app.goo.gl/abc ")
        XCTAssertTrue(meal.placeIsLink)
        XCTAssertEqual(meal.mapsURL?.absoluteString, "https://maps.app.goo.gl/abc")
    }

    func testAddressOpensDirections() throws {
        let meal = Meal(name: "そば", place: "札幌駅")
        XCTAssertFalse(meal.placeIsLink)
        let url = try XCTUnwrap(meal.mapsURL)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "www.google.com")
        XCTAssertEqual(components.path, "/maps/dir/")
        XCTAssertEqual(components.queryItems?.first { $0.name == "destination" }?.value, "札幌駅")
        XCTAssertEqual(components.queryItems?.first { $0.name == "api" }?.value, "1")
    }

    func testNonWebSchemeIsTreatedAsAddress() {
        let meal = Meal(name: "x", place: "tel:0123")
        XCTAssertFalse(meal.placeIsLink)
        XCTAssertEqual(meal.mapsURL?.host, "www.google.com")
    }

    func testEmptyPlaceHasNoURL() {
        XCTAssertNil(Meal(name: "x", place: nil).mapsURL)
        XCTAssertNil(Meal(name: "x", place: "  \n").mapsURL)
        XCTAssertFalse(Meal(name: "x", place: "").placeIsLink)
    }

    /// Sorting by name converts kanji to readings and uses gojuon order
    func testSortKeyOrdersByReading() {
        let names = ["ラーメン", "寿司", "カレー", "そば"]
        let sorted = names
            .map { Meal(name: $0) }
            .sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
            .map(\.name)
        XCTAssertEqual(sorted, ["カレー", "寿司", "そば", "ラーメン"])
    }

    /// Katakana is also normalized to hiragana for sorting (the long vowel mark "ー" becomes "え", but that is no problem for the sort order)
    func testSortKeyTurnsKatakanaIntoHiragana() {
        XCTAssertTrue(Meal(name: "カレー").sortKey.hasPrefix("かれ"), Meal(name: "カレー").sortKey)
        XCTAssertEqual(Meal(name: "Pizza").sortKey, "Pizza")
        let sorted = ["そば", "カレー", "うどん"]
            .map { Meal(name: $0) }
            .sorted { $0.sortKey.localizedStandardCompare($1.sortKey) == .orderedAscending }
            .map(\.name)
        XCTAssertEqual(sorted, ["うどん", "カレー", "そば"])
    }

    func testSortOrderTitles() {
        XCTAssertEqual(SortOrder.allCases.map(\.title), ["名前順", "追加順", "選択中を上に"])
    }

    func testStoreRoundTrip() {
        let meals = [Meal(name: "カレー"), Meal(name: "そば", isSelected: false, place: "駅", memo: "大盛り")]
        FortuneMealStore.saveMeals(meals)
        XCTAssertEqual(FortuneMealStore.loadMeals(), meals)
        let presets = [Preset(name: "さっぱり", mealIDs: [meals[1].id])]
        FortuneMealStore.savePresets(presets)
        XCTAssertEqual(FortuneMealStore.loadPresets(), presets)
    }

    /// Migration from the old app (capsulets://import/fortuneMeal)
    func testImportFromOldApp() throws {
        let meal = Meal(name: "牛丼")
        let export = FortuneMealStore.Export(
            version: 1, meals: [meal, Meal(name: "定食")],
            presets: [Preset(name: "こってり", mealIDs: [meal.id])], sortOrder: "added"
        )
        let data = try JSONEncoder().encode(export)
        let importer = try XCTUnwrap(CapsuletRegistry.capsulet(id: "fortuneMeal")?.importer)
        XCTAssertEqual(try importer.describe(data), "候補2件、プリセット1件")
        try importer.apply(data)
        XCTAssertEqual(FortuneMealStore.loadMeals()?.map(\.name), ["牛丼", "定食"])
        XCTAssertEqual(FortuneMealStore.loadPresets()?.first?.mealIDs, [meal.id])
        XCTAssertEqual(AppGroup.defaults.string(forKey: FortuneMealStore.sortOrderKey), "added")
    }

    func testImportRejectsBrokenData() throws {
        let importer = try XCTUnwrap(CapsuletRegistry.capsulet(id: "fortuneMeal")?.importer)
        XCTAssertThrowsError(try importer.describe(Data("{}".utf8)))
        XCTAssertThrowsError(try importer.describe(Data("not json".utf8)))
    }

    func testRegistry() {
        XCTAssertEqual(CapsuletRegistry.all.map(\.id), ["fortuneMeal", "keyboard", "locationLog"])
        XCTAssertNil(CapsuletRegistry.capsulet(id: "unknown"))
        XCTAssertNil(CapsuletRegistry.capsulet(id: "keyboard")?.importer)
    }
}

/// Settings saved by the app and read by the keyboard extension
final class SharedKeyboardSettingsTests: XCTestCase {
    override func tearDown() {
        KeyboardSettings.accentColor = KeyboardSettings.defaultAccentColor
        KeyboardSettings.wideAlignment = .center
        KeyboardSettings.deleteFlickDistance = KeyboardSettings.defaultDeleteFlickDistance
        SnippetStore.save([])
        KeyboardLog.clear()
    }

    func testSettingsAreStoredInAppGroupWithPrefix() {
        KeyboardSettings.accentColor = "FF9500"
        KeyboardSettings.wideAlignment = .leading
        KeyboardSettings.deleteFlickDistance = 48
        let defaults = AppGroup.defaults
        XCTAssertEqual(defaults.string(forKey: "keyboard.accentColor"), "FF9500")
        XCTAssertEqual(defaults.string(forKey: "keyboard.wideAlignment"), "leading")
        XCTAssertEqual(defaults.double(forKey: "keyboard.deleteFlickDistance"), 48)
    }

    func testUnknownStoredAlignmentFallsBackToCenter() {
        AppGroup.defaults.set("diagonal", forKey: "keyboard.wideAlignment")
        XCTAssertEqual(KeyboardSettings.wideAlignment, .center)
    }

    func testChoicesContainDefaults() {
        XCTAssertTrue(KeyboardSettings.accentColorChoices.contains { $0.hex == KeyboardSettings.defaultAccentColor })
        XCTAssertTrue(KeyboardSettings.deleteFlickDistanceChoices.contains { $0.distance == KeyboardSettings.defaultDeleteFlickDistance })
    }

    func testAppGroupIDIsDerivedFromBundleID() {
        XCTAssertEqual(AppGroup.id, "group." + (Bundle.main.bundleIdentifier ?? ""))
    }

    func testSnippetsBrokenDataLoadsAsEmpty() {
        AppGroup.defaults.set(Data("broken".utf8), forKey: "keyboard.snippets")
        XCTAssertEqual(SnippetStore.load(), [])
    }

    /// The keyboard log (a file in the App Group). The app's "Keyboard log" screen reads this
    func testKeyboardLogWritesAndClears() throws {
        try XCTSkipIf(
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id) == nil,
            "App Group の場所が使えない（テスト用アプリの entitlements が効いていない）"
        )
        KeyboardLog.clear()
        KeyboardLog.add("1行目")
        KeyboardLog.add("2行目")
        KeyboardLog.flush()
        let lines = KeyboardLog.load().map(\.line)
        XCTAssertEqual(lines.count, 2)
        // Newest first. The time and memory usage are added at the front
        XCTAssertTrue(lines[0].hasSuffix(" 2行目"), lines[0])
        XCTAssertTrue(lines[1].contains("MB] 1行目"), lines[1])
        XCTAssertTrue(KeyboardLog.text().contains("1行目"))
        KeyboardLog.clear()
        XCTAssertTrue(KeyboardLog.load().isEmpty)
    }
}
