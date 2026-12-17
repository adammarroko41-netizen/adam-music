import XCTest

final class QueueSwipeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    func testSwipeRightBuildsPriorityQueueAndSleepTimerWorks() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()

        let songs = app.buttons["Songs"]
        require(songs.waitForExistence(timeout: 20), "Songs-Eintrag fehlt")
        songs.tap()

        let first = app.buttons["song.Test Song 1"]
        require(first.waitForExistence(timeout: 10), "Song 1 fehlt")
        first.tap()
        let mini = app.descendants(matching: .any)["miniPlayer"].firstMatch
        require(mini.waitForExistence(timeout: 10), "Mini-Player erscheint nicht")

        enqueue("Test Song 2")
        enqueue("Test Song 3")

        mini.tap()
        let queueButton = app.buttons["queueButton"]
        require(queueButton.waitForExistence(timeout: 10), "Warteschlangen-Knopf fehlt")
        queueButton.tap()

        let one = app.staticTexts["upnext-1"]
        require(one.waitForExistence(timeout: 5), "upnext-1 fehlt")
        XCTAssertEqual(one.label, "Test Song 2")
        XCTAssertEqual(app.staticTexts["upnext-2"].label, "Test Song 3")
        XCTAssertFalse(app.staticTexts["upnext-3"].exists)

        let sleep = app.buttons["sleepTimerButton"]
        require(sleep.waitForExistence(timeout: 5), "Sleep-Timer-Knopf fehlt")
        XCTAssertEqual(sleep.value as? String, "aus")
        sleep.tap()
        let fifteen = app.buttons["15 Minuten"]
        require(fifteen.waitForExistence(timeout: 5), "Menüpunkt 15 Minuten fehlt")
        fifteen.tap()
        let active = NSPredicate(format: "value == %@", "aktiv")
        require(XCTWaiter.wait(for: [expectation(for: active, evaluatedWith: sleep)], timeout: 5) == .completed,
                "Sleep-Timer zeigt nicht „aktiv“")

        app.buttons["closePlayer"].tap()
        require(mini.waitForExistence(timeout: 10), "Mini-Player nach Schließen fehlt")
    }

    private func enqueue(_ title: String) {
        let row = app.buttons["song.\(title)"]
        require(row.waitForExistence(timeout: 10), "\(title) fehlt")
        row.swipeRight()
        // A full swipe enqueues at once; a partial one reveals the button. The toast lives ~1.6 s, so poll both.
        let action = app.buttons["Als Nächstes"]
        let toast = app.staticTexts["toast"]
        let deadline = Date().addingTimeInterval(6)
        while Date() < deadline {
            if toast.exists { return }
            if action.exists && action.isHittable { action.tap() }
            usleep(100_000)
        }
        require(false, "Kein Toast nach Wischen auf \(title)")
    }

    /// Fails with the current UI tree, so a CI log alone shows what was on screen.
    private func require(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        if !condition {
            XCTFail("\(message)\n\(app.debugDescription)", file: file, line: line)
        }
    }
}
