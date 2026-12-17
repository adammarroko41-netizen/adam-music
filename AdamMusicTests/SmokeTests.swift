import XCTest
@testable import AdamMusic

final class SmokeTests: XCTestCase {
    func testHostAppBundleIdentifier() {
        XCTAssertEqual(Bundle.main.bundleIdentifier, "app.adammusic.player")
    }
}
