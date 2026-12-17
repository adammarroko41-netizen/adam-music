import XCTest

final class LaunchUITests: XCTestCase {
    func testAppLaunchesIntoLibraryTab() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Bibliothek"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Songs"].waitForExistence(timeout: 15))
    }
}
