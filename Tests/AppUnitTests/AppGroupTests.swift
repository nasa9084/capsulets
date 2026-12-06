import XCTest
@testable import AppTestHost

/// The part that builds the App Group ID from the Bundle ID
final class AppGroupTests: XCTestCase {
    func testAppGroupIDIsDerivedFromBundleID() {
        XCTAssertEqual(AppGroup.id, "group." + (Bundle.main.bundleIdentifier ?? ""))
    }

    func testExtensionSuffixUsesBaseGroup() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Share"), "group.com.nasa9084.capsulets")
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.ABCDE12345.Share"),
                       "group.com.nasa9084.capsulets.ABCDE12345")
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Keyboard"), "group.com.nasa9084.capsulets")
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Widgets"), "group.com.nasa9084.capsulets")
    }

    func testAppWithoutSuffixKeepsItsBundleID() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets"), "group.com.nasa9084.capsulets")
    }

    func testSideStoreTeamIDSuffixIsKept() {
        // SideStore appends the team ID, so the extension suffix is not at the end and nothing is removed
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.ABCDE12345"),
                       "group.com.nasa9084.capsulets.ABCDE12345")
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Keyboard.ABCDE12345"),
                       "group.com.nasa9084.capsulets.Keyboard.ABCDE12345")
    }
}
