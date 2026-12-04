import XCTest
@testable import AppTestHost

/// The part that builds the App Group ID from the Bundle ID
final class AppGroupTests: XCTestCase {
    func testCapsuletsKeyboardExtensionUsesBaseGroup() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Keyboard"), "group.com.nasa9084.capsulets")
    }

    func testKanariaLowercaseKeyboardExtensionUsesAppGroup() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "tech.web-apps.kanaria.keyboard"), "group.tech.web-apps.kanaria")
    }

    func testWidgetsExtensionUsesAppGroup() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Widgets"), "group.com.nasa9084.capsulets")
    }

    func testAppWithoutSuffixKeepsItsBundleID() {
        XCTAssertEqual(AppGroup.groupID(forBundleID: "tech.web-apps.kanaria"), "group.tech.web-apps.kanaria")
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets"), "group.com.nasa9084.capsulets")
    }

    func testSideStoreTeamIDSuffixIsKept() {
        // SideStore appends the team ID, so the extension suffix is not at the end and nothing is removed
        XCTAssertEqual(AppGroup.groupID(forBundleID: "com.nasa9084.capsulets.Keyboard.ABCDE12345"),
                       "group.com.nasa9084.capsulets.Keyboard.ABCDE12345")
    }
}
