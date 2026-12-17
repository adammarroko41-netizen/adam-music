import XCTest

final class QueueSwipeUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testSwipeRightBuildsPriorityQueueAndSleepTimerWorks() {
        let app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()

        let songs = app.buttons["Songs"]
        XCTAssertTrue(songs.waitForExistence(timeout: 20))
        songs.tap()

        let first = app.buttons["song.Test Song 1"]
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap()
        let mini = app.descendants(matching: .any)["miniPlayer"].firstMatch
        XCTAssertTrue(mini.waitForExistence(timeout: 10))

        enqueue("Test Song 2", in: app)
        enqueue("Test Song 3", in: app)

        mini.tap()
        let queueButton = app.buttons["queueButton"]
        XCTAssertTrue(queueButton.waitForExistence(timeout: 10))
        queueButton.tap()

        let one = app.staticTexts["upnext-1"]
        XCTAssertTrue(one.waitForExistence(timeout: 5))
        XCTAssertEqual(one.label, "Test Song 2")
        XCTAssertEqual(app.staticTexts["upnext-2"].label, "Test Song 3")
        XCTAssertFalse(app.staticTexts["upnext-3"].exists)

        let sleep = app.buttons["sleepTimerButton"]
        XCTAssertEqual(sleep.value as? String, "aus")
        sleep.tap()
        let fifteen = app.buttons["15 Minuten"]
        XCTAssertTrue(fifteen.waitForExistence(timeout: 5))
        fifteen.tap()
        XCTAssertEqual(sleep.value as? String, "aktiv")

        app.buttons["closePlayer"].tap()
        XCTAssertTrue(mini.waitForExistence(timeout: 10))
    }

    private func enqueue(_ title: String, in app: XCUIApplication) {
        let row = app.buttons["song.\(title)"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.swipeRight()
        let action = app.buttons["Als Nächstes"]
        if action.waitForExistence(timeout: 1.5) { action.tap() }
        XCTAssertTrue(app.staticTexts["toast"].waitForExistence(timeout: 5))
    }
}
