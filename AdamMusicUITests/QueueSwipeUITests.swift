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

        // „•••“ on a row → „Zur Warteschlange hinzufügen“ keeps the priority order.
        let more = app.buttons["more.Test Song 4"]
        require(more.waitForExistence(timeout: 10), "•••-Knopf an Song 4 fehlt")
        more.tap()
        let menuEnqueue = app.buttons["menu.enqueue"]
        require(menuEnqueue.waitForExistence(timeout: 5), "Menüpunkt Zur Warteschlange hinzufügen fehlt")
        menuEnqueue.tap()
        let third = app.staticTexts.matching(NSPredicate(format: "label == %@", "Als Nächstes · Priorität 3")).firstMatch
        require(third.waitForExistence(timeout: 5), "Kein Toast „Priorität 3“ nach dem Menü")

        mini.tap()
        let queueButton = app.buttons["queueButton"]
        require(queueButton.waitForExistence(timeout: 10), "Warteschlangen-Knopf fehlt")
        queueButton.tap()

        let one = app.staticTexts["upnext-1"]
        require(one.waitForExistence(timeout: 5), "upnext-1 fehlt")
        XCTAssertEqual(one.label, "Test Song 2")
        XCTAssertEqual(app.staticTexts["upnext-2"].label, "Test Song 3")
        XCTAssertEqual(app.staticTexts["upnext-3"].label, "Test Song 4")
        XCTAssertFalse(app.staticTexts["upnext-4"].exists)

        // ∞ and crossfade switch on and back off (settings persist across launches).
        for id in ["autoplayButton", "crossfadeButton"] {
            let toggle = app.buttons[id]
            require(toggle.waitForExistence(timeout: 5), "\(id) fehlt")
            XCTAssertEqual(toggle.value as? String, "aus")
            toggle.tap()
            waitFor(toggle, value: "an")
            toggle.tap()
            waitFor(toggle, value: "aus")
        }

        // Sleep timer via the player's „•••“ menu.
        XCTAssertFalse(app.descendants(matching: .any)["sleepTimerIndicator"].exists)
        let playerMore = app.buttons["moreButton"]
        require(playerMore.waitForExistence(timeout: 5), "•••-Knopf im Player fehlt")
        playerMore.tap()
        let sleep = app.buttons["menu.sleepTimer"]
        require(sleep.waitForExistence(timeout: 5), "Menüpunkt Sleeptimer fehlt")
        sleep.tap()
        let fifteen = app.buttons["15 Minuten"]
        require(fifteen.waitForExistence(timeout: 5), "Menüpunkt 15 Minuten fehlt")
        fifteen.tap()
        require(app.descendants(matching: .any)["sleepTimerIndicator"].waitForExistence(timeout: 5),
                "Sleep-Timer-Anzeige erscheint nicht")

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

    private func waitFor(_ element: XCUIElement, value: String) {
        let predicate = NSPredicate(format: "value == %@", value)
        require(XCTWaiter.wait(for: [expectation(for: predicate, evaluatedWith: element)], timeout: 5) == .completed,
                "\(element.identifier) zeigt nicht „\(value)“")
    }

    /// Fails with the current UI tree, so a CI log alone shows what was on screen.
    private func require(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        if !condition {
            XCTFail("\(message)\n\(app.debugDescription)", file: file, line: line)
        }
    }
}
