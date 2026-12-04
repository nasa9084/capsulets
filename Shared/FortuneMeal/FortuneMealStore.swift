import Foundation

struct Meal: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var isSelected: Bool = true
    /// A Google Maps share link, or an address or shop name
    var place: String?
    var memo: String?
}

extension Meal {
    private var trimmedPlace: String? {
        guard let place = place?.trimmingCharacters(in: .whitespacesAndNewlines), !place.isEmpty else { return nil }
        return place
    }

    /// If place is a link, open it as is (the shop's page). If it is an address or shop name, open Google Maps directions
    var placeIsLink: Bool {
        guard let place = trimmedPlace, let url = URL(string: place) else { return false }
        return url.scheme == "https" || url.scheme == "http"
    }

    var mapsURL: URL? {
        guard let place = trimmedPlace else { return nil }
        if placeIsLink { return URL(string: place) }
        var components = URLComponents(string: "https://www.google.com/maps/dir/")!
        components.queryItems = [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "destination", value: place),
        ]
        return components.url
    }
}

/// A saved, named way of choosing candidates ("rich", "light", and so on)
struct Preset: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var mealIDs: Set<UUID>
}

/// Gohan Kuji data (saved in the App Group's UserDefaults)
enum FortuneMealStore {
    private static let storage = CapsuletStorage(prefix: "fortuneMeal")

    private enum Key {
        static let meals = "meals"
        static let presets = "presets"
        static let sortOrder = "sortOrder"
    }

    /// The key for saving the sort order with `@AppStorage` (saved on the App Group side)
    static var sortOrderKey: String { storage.key(Key.sortOrder) }

    static func loadMeals() -> [Meal]? { storage.decode([Meal].self, Key.meals) }
    static func saveMeals(_ meals: [Meal]) { storage.encode(meals, Key.meals) }

    static func loadPresets() -> [Preset]? { storage.decode([Preset].self, Key.presets) }
    static func savePresets(_ presets: [Preset]) { storage.encode(presets, Key.presets) }

    // MARK: - Migration from the old app (Gohan Kuji)

    /// Data the old app hands over via `capsulets://import/fortuneMeal?data=...`
    struct Export: Codable {
        var version: Int
        var meals: [Meal]
        var presets: [Preset]
        var sortOrder: String?
    }

    static func decodeExport(_ data: Data) throws -> Export {
        try JSONDecoder().decode(Export.self, from: data)
    }

    static func applyExport(_ export: Export) {
        saveMeals(export.meals)
        savePresets(export.presets)
        if let sortOrder = export.sortOrder {
            storage.set(sortOrder, Key.sortOrder)
        }
    }
}
