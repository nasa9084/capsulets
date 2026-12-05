import XCTest
@testable import AppTestHost

/// Files for carrying data over to another device (Gohan Kuji)
enum ReadErrorKind: Equatable {
    case tooLarge, notBackup, newerVersion, other

    init(_ error: Error) {
        switch error as? BackupFile.ReadError {
        case .tooLarge: self = .tooLarge
        case .notBackup: self = .notBackup
        case .newerVersion: self = .newerVersion
        case nil: self = .other
        }
    }
}

func assertReadError<T>(
    _ kind: ReadErrorKind, _ expression: @autoclosure () throws -> T, _ message: String = "",
    file: StaticString = #filePath, line: UInt = #line
) {
    XCTAssertThrowsError(try expression(), message, file: file, line: line) { error in
        XCTAssertEqual(ReadErrorKind(error), kind, "\(message): \(error)", file: file, line: line)
    }
}

final class FortuneMealBackupTests: XCTestCase {
    private func data(_ export: FortuneMealStore.Export) throws -> Data {
        try JSONEncoder().encode(export)
    }

    private func export(meals: [Meal], presets: [Preset] = [], sortOrder: String? = nil, version: Int = 1) -> FortuneMealStore.Export {
        FortuneMealStore.Export(version: version, meals: meals, presets: presets, sortOrder: sortOrder)
    }

    func testRoundTrip() throws {
        let meals = [Meal(name: "カレー"), Meal(name: "そば", isSelected: false, place: "駅", memo: "大盛り")]
        let presets = [Preset(name: "さっぱり", mealIDs: [meals[1].id])]
        let file = try FortuneMealBackup.fileData(meals: meals, presets: presets, sortOrder: "added")
        let read = try FortuneMealBackup.decode(file)
        XCTAssertEqual(read.meals, meals)
        XCTAssertEqual(read.presets, presets)
        XCTAssertEqual(read.sortOrder, "added")
        XCTAssertEqual(read.version, FortuneMealBackup.currentVersion)
        XCTAssertEqual(FortuneMealBackup.summary(read), "候補2件、プリセット1件")
    }

    func testNewerVersionIsRejected() throws {
        assertReadError(.newerVersion, try FortuneMealBackup.decode(data(export(meals: [], version: 2))))
    }

    func testBrokenOrOldVersionIsNotBackup() throws {
        assertReadError(.notBackup, try FortuneMealBackup.decode(Data("not json".utf8)))
        assertReadError(.notBackup, try FortuneMealBackup.decode(Data("{}".utf8)))
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], version: 0))))
    }

    func testTooManyItemsIsNotBackup() throws {
        let many = (0...FortuneMealBackup.maxMeals).map { Meal(name: "\($0)") }
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: many))), "候補が多すぎる")
        let presets = (0...FortuneMealBackup.maxPresets).map { Preset(name: "\($0)", mealIDs: []) }
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: presets))), "プリセットが多すぎる")
        // Exactly at the limit can be read
        let limit = (0..<FortuneMealBackup.maxMeals).map { Meal(name: "\($0)") }
        XCTAssertEqual(try FortuneMealBackup.decode(data(export(meals: limit))).meals.count, FortuneMealBackup.maxMeals)
    }

    func testTextTooLongIsNotBackup() throws {
        let long = String(repeating: "あ", count: FortuneMealBackup.maxTextLength + 1)
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: long)]))), "名前")
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: "a", place: long)]))), "お店")
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [Meal(name: "a", memo: long)]))), "メモ")
        assertReadError(
            .notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: [Preset(name: long, mealIDs: [])]))), "プリセット名"
        )
        let justFits = String(repeating: "あ", count: FortuneMealBackup.maxTextLength)
        XCTAssertNoThrow(try FortuneMealBackup.decode(data(export(meals: [Meal(name: justFits)]))))
    }

    func testDuplicateIDsAreNotBackup() throws {
        let id = UUID()
        let meals = [Meal(id: id, name: "a"), Meal(id: id, name: "b")]
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: meals))), "候補の ID")
        let presetID = UUID()
        let presets = [Preset(id: presetID, name: "x", mealIDs: []), Preset(id: presetID, name: "y", mealIDs: [])]
        assertReadError(.notBackup, try FortuneMealBackup.decode(data(export(meals: [], presets: presets))), "プリセットの ID")
    }

    func testPresetItemsPointingAtMissingMealsAreDropped() throws {
        let meal = Meal(name: "a")
        let preset = Preset(name: "p", mealIDs: [meal.id, UUID(), UUID()])
        let read = try FortuneMealBackup.decode(data(export(meals: [meal], presets: [preset])))
        XCTAssertEqual(read.presets.first?.mealIDs, [meal.id])
        XCTAssertEqual(read.presets.first?.id, preset.id)
    }

    func testUnknownSortOrderIsDropped() throws {
        XCTAssertNil(try FortuneMealBackup.decode(data(export(meals: [], sortOrder: "random"))).sortOrder)
        XCTAssertEqual(try FortuneMealBackup.decode(data(export(meals: [], sortOrder: "selectedFirst"))).sortOrder, "selectedFirst")
        XCTAssertNil(try FortuneMealBackup.decode(data(export(meals: []))).sortOrder)
    }
}

final class BackupFileTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func file(size: Int) throws -> URL {
        let url = directory.appending(path: "\(size).json")
        try Data(repeating: 0x20, count: size).write(to: url)
        return url
    }

    func testReadSizeLimit() throws {
        XCTAssertEqual(try BackupFile.read(file(size: 100), maxSize: 100).count, 100)
        XCTAssertEqual(try BackupFile.read(file(size: 0), maxSize: 100).count, 0)
        assertReadError(.tooLarge, try BackupFile.read(file(size: 101), maxSize: 100))
    }

    func testMissingFileThrows() {
        XCTAssertThrowsError(try BackupFile.read(directory.appending(path: "none.json"), maxSize: 100))
    }

    func testFilename() {
        let date = Date(timeIntervalSince1970: 1_764_547_200) // 2025-12-01 UTC
        XCTAssertTrue(BackupFile.filename("fortune-meal", date: date).hasPrefix("capsulets-fortune-meal-2025-1"))
        XCTAssertTrue(BackupFile.filename("fortune-meal", date: date).hasSuffix(".json"))
    }
}
