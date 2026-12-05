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
        XCTAssertEqual(CapsuletRegistry.all.map(\.id), ["fortuneMeal", "clips"])
        XCTAssertNil(CapsuletRegistry.capsulet(id: "unknown"))
        // The keyboard and Ashiato moved to their own repositories (nasa9084/kanaria, nasa9084/wherebook)
        XCTAssertNil(CapsuletRegistry.capsulet(id: "keyboard"))
        XCTAssertNil(CapsuletRegistry.capsulet(id: "locationLog"))
    }
}

