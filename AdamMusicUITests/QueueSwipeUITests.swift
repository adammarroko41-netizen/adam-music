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
        // The LNPopupUI bar has no identifier of its own; its „Nächster Titel“ button marks it.
        let mini = app.buttons["Nächster Titel"]
        require(mini.waitForExistence(timeout: 10), "Mini-Player erscheint nicht")
        // Paused, so a slow CI machine can never let song 1 end and pull song 2 out of the queue.
        tapWhenReady(app.buttons["Pause"], "Pause-Knopf im Mini-Player fehlt")
        require(app.buttons["Wiedergabe"].waitForExistence(timeout: 5), "Wiedergabe pausiert nicht")

        enqueue("Test Song 2")
        enqueue("Test Song 3")

        // „•••“ on a row → „Zur Warteschlange hinzufügen“ keeps the priority order.
        let more = app.buttons["more.Test Song 4"]
        tapWhenReady(more, "•••-Knopf an Song 4 fehlt")
        let menuEnqueue = app.buttons["menu.enqueue"]
        tapWhenReady(menuEnqueue, "Menüpunkt Zur Warteschlange hinzufügen fehlt")
        // The toast is too short-lived to assert reliably after a sheet; upnext-3 below proves the order.

        openPlayer(from: mini)
        let queueButton = app.buttons["queueButton"]
        require(queueButton.waitForExistence(timeout: 10), "Warteschlangen-Knopf fehlt")
        queueButton.tap()

        let one = row("upnext-1")
        require(one.waitForExistence(timeout: 5), "upnext-1 fehlt")
        XCTAssertEqual(one.label, "Test Song 2")
        XCTAssertEqual(row("upnext-2").label, "Test Song 3")
        XCTAssertEqual(row("upnext-3").label, "Test Song 4")
        XCTAssertFalse(row("upnext-4").exists)

        // Tapping a song in „Als Nächstes“ plays it now; the one before it is skipped.
        tapWhenReady(row("upnext-2"), "upnext-2 nicht antippbar")
        require(waitUntilGone(row("upnext-2")), "Antippen in „Als Nächstes“ spielt den Song nicht")
        XCTAssertEqual(row("upnext-1").label, "Test Song 4")
        // Same in „Aus …“: the second song there becomes the current one.
        let upcoming = row("upcoming-2")
        require(upcoming.waitForExistence(timeout: 5), "upcoming-2 fehlt")
        let target = upcoming.label
        tapWhenReady(upcoming, "upcoming-2 nicht antippbar")
        require(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@ AND identifier BEGINSWITH 'up'", target))
            .firstMatch.waitForNonExistence(timeout: 5), "Antippen in „Aus …“ spielt den Song nicht")

        // Shuffle sits next to the play button.
        let shuffle = app.buttons["shuffleButton"]
        tapWhenReady(shuffle, "Zufall-Knopf im Player fehlt")
        waitFor(shuffle, value: "an")
        shuffle.tap()
        waitFor(shuffle, value: "aus")
        require(app.staticTexts["qualityLabel"].waitForExistence(timeout: 5), "Qualitätsanzeige fehlt")
        shot("warteschlange")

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

        // Sleep timer with the moon right in the player …
        let indicator = app.descendants(matching: .any)["sleepTimerIndicator"]
        XCTAssertFalse(indicator.exists)
        tapWhenReady(app.buttons["sleepButton"], "Mond-Knopf im Player fehlt")
        tapWhenReady(app.buttons["15 Minuten"], "Menüpunkt 15 Minuten fehlt")
        require(indicator.waitForExistence(timeout: 5), "Sleep-Timer-Anzeige erscheint nicht")

        // … and off again through the „•••“ menu.
        tapWhenReady(app.buttons["moreButton"], "•••-Knopf im Player fehlt")
        tapWhenReady(app.buttons["menu.sleepTimer"], "Menüpunkt Sleeptimer fehlt")
        require(app.buttons["sleep.startCustom"].waitForExistence(timeout: 5), "Eigene Zeit fehlt")
        shot("sleeptimer")
        tapWhenReady(app.buttons["Timer aus"], "Menüpunkt Timer aus fehlt")
        require(waitUntilGone(indicator), "Sleep-Timer läuft nach „Timer aus“ weiter")

        // Swipe down from the top closes the player (no arrow any more).
        let top = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        top.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        require(waitUntilGone(queueButton), "Player schließt beim Herunterwischen nicht")
        let back = NSPredicate(format: "exists == true AND hittable == true")
        require(XCTWaiter.wait(for: [expectation(for: back, evaluatedWith: mini)], timeout: 10) == .completed,
                "Mini-Player nach Schließen fehlt")
    }

    /// Swipes until the row reports its queue place. The row's value stays (unlike the 1.6 s toast),
    /// so a slow machine can never make the test swipe twice and queue the song twice.
    private func enqueue(_ title: String) {
        let row = app.buttons["song.\(title)"]
        require(row.waitForExistence(timeout: 10), "\(title) fehlt")
        // A full swipe enqueues at once; a partial one reveals the button.
        // A tap while the button is still sliding in only closes the row, so let it settle and retry the swipe.
        let queued = NSPredicate(format: "value BEGINSWITH %@", "In der Warteschlange")
        let action = app.buttons["Einreihen"]
        for _ in 0..<3 {
            row.swipeRight()
            let deadline = Date().addingTimeInterval(4)
            while Date() < deadline {
                if queued.evaluate(with: row) { return }
                if action.exists && action.isHittable {
                    usleep(500_000)
                    if queued.evaluate(with: row) { return }
                    if action.exists { action.tap() }
                }
                usleep(200_000)
            }
        }
        require(false, "\(title) kommt nach dem Wischen nicht in die Warteschlange")
    }

    /// Several songs at once into a new playlist, then settings and „Zuletzt gespielt“.
    func testMultiSelectIntoPlaylistSettingsAndRecentlyPlayed() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()

        let songs = app.buttons["Songs"]
        require(songs.waitForExistence(timeout: 20), "Songs-Eintrag fehlt")
        songs.tap()
        tapWhenReady(app.buttons["selectButton"], "Auswählen-Knopf fehlt")
        tapWhenReady(app.staticTexts["Test Song 1"], "Song 1 in der Auswahl fehlt")
        tapWhenReady(app.staticTexts["Test Song 3"], "Song 3 in der Auswahl fehlt")
        let add = app.buttons["addSelectionToPlaylist"]
        require(add.waitForExistence(timeout: 5), "Hinzufügen-Knopf fehlt")
        XCTAssertTrue(add.label.contains("2"), "Auswahl zählt nicht 2 Songs: \(add.label)")
        tapWhenReady(add, "Hinzufügen-Knopf nicht antippbar")
        tapWhenReady(app.buttons["Neue Playlist"], "Neue Playlist fehlt")
        let name = app.alerts.textFields.firstMatch
        require(name.waitForExistence(timeout: 5), "Namensfeld fehlt")
        name.typeText("Mix")
        tapWhenReady(app.alerts.buttons["Erstellen"], "Erstellen fehlt")

        // Play one song so „Zuletzt gespielt“ has something to show.
        tapWhenReady(app.buttons["song.Test Song 2"], "Song 2 fehlt nach der Auswahl")
        tapWhenReady(app.buttons["Pause"], "Pause-Knopf im Mini-Player fehlt")
        tapWhenReady(app.navigationBars.buttons["Bibliothek"], "Zurück zur Bibliothek fehlt")
        require(app.buttons["newest.Unbekanntes Album"].waitForExistence(timeout: 10), "Zuletzt hinzugefügt fehlt")
        shot("bibliothek")
        app.swipeUp()
        require(app.buttons["recent.Unbekanntes Album"].waitForExistence(timeout: 10), "Zuletzt gespielt fehlt")

        app.swipeDown()
        tapWhenReady(app.buttons["Playlists"], "Playlists fehlt")
        let mix = app.buttons["playlist.Mix"]
        require(mix.waitForExistence(timeout: 5), "Playlist-Kachel Mix fehlt")
        XCTAssertTrue(app.staticTexts["2 Songs"].exists, "Playlist Mix hat nicht 2 Songs")

        // Play from the playlist, so „Zuletzt gespielt“ holds two tiles: Mix and the album.
        mix.tap()
        tapWhenReady(app.buttons["song.Test Song 1"], "Song 1 in Mix fehlt")
        tapWhenReady(app.buttons["Pause"], "Pause-Knopf im Mini-Player fehlt")
        tapWhenReady(app.navigationBars.buttons["Playlists"], "Zurück zu Playlists fehlt")
        tapWhenReady(app.navigationBars.buttons["Bibliothek"], "Zurück zur Bibliothek fehlt")
        // One tap on a tile opens exactly that playlist, one level deep – not every recent at once.
        app.swipeUp()
        tapWhenReady(app.buttons["recent.Mix"], "Mix unter Zuletzt gespielt fehlt")
        let mixBar = app.navigationBars["Mix"]
        require(mixBar.waitForExistence(timeout: 5), "Kachel öffnet nicht die Playlist Mix")
        require(mixBar.buttons["Bibliothek"].waitForExistence(timeout: 5), "Unter Mix liegen weitere Seiten gestapelt")
        mixBar.buttons["Bibliothek"].tap()

        // Settings: folders, crossfade 1–12 s.
        app.tabBars.buttons["Einstellungen"].tap()
        require(app.buttons["settings.addFolder"].waitForExistence(timeout: 5), "Ordner hinzufügen fehlt")
        let crossfade = app.switches["settings.crossfade"]
        require(crossfade.waitForExistence(timeout: 5), "Überblenden-Schalter fehlt")
        // The switch itself sits at the right edge of the row.
        crossfade.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        let seconds = app.sliders["settings.crossfadeSeconds"]
        require(seconds.waitForExistence(timeout: 5), "Regler für die Überblend-Dauer fehlt")
        // The floating mini player covers the end of the form until it is scrolled up.
        app.swipeUp()
        seconds.adjust(toNormalizedSliderPosition: 1)
        require(app.staticTexts["Dauer: 12 Sekunden"].waitForExistence(timeout: 5), "Dauer zeigt nicht 12 Sekunden")
    }

    /// Queue rows are tappable, so they show up as buttons, not as static texts.
    private func row(_ identifier: String) -> XCUIElement { app.descendants(matching: .any)[identifier] }

    /// Artist page with album covers, and deleting a playlist only after a question.
    func testArtistAlbumsAndDeletingAPlaylistAsksFirst() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library"]
        app.launch()
        require(app.buttons["Künstler"].waitForExistence(timeout: 20), "Künstler fehlt")
        app.buttons["Künstler"].tap()
        tapWhenReady(app.buttons["Test Artist"], "Künstler-Zeile fehlt")
        tapWhenReady(app.buttons["artistAlbum.Unbekanntes Album"], "Album auf der Künstlerseite fehlt")
        tapWhenReady(app.navigationBars.buttons["Test Artist"], "Album öffnet nicht genau eine Seite")
        tapWhenReady(app.navigationBars.buttons["Künstler"], "Zurück zu Künstler fehlt")
        tapWhenReady(app.navigationBars.buttons["Bibliothek"], "Zurück zur Bibliothek fehlt")

        tapWhenReady(app.buttons["Playlists"], "Playlists fehlt")
        tapWhenReady(app.buttons["Neue Playlist"], "Neue Playlist fehlt")
        let name = app.alerts.textFields.firstMatch
        require(name.waitForExistence(timeout: 5), "Namensfeld fehlt")
        name.typeText("Weg")
        tapWhenReady(app.alerts.buttons["Erstellen"], "Erstellen fehlt")
        let tile = app.buttons["playlist.Weg"]
        tapWhenReady(tile, "Playlist Weg fehlt")
        tapWhenReady(app.buttons["Playlist-Optionen"], "Optionen fehlen")
        require(app.buttons["Umbenennen"].waitForExistence(timeout: 5), "Umbenennen fehlt")
        tapWhenReady(app.buttons["Löschen"], "Löschen fehlt")
        let confirm = app.buttons["Playlist löschen"]
        require(confirm.waitForExistence(timeout: 5), "Löschen fragt nicht nach")
        confirm.firstMatch.tap()
        require(tile.waitForNonExistence(timeout: 10), "Playlist ist nach dem Löschen noch da")
    }

    /// Words in any order, what was opened shows up under „Zuletzt gesucht“ and can be cleared.
    func testSearchRemembersWhatWasOpened() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library", "-uitest-long-title"]
        app.launch()
        require(app.buttons["Songs"].waitForExistence(timeout: 20), "Songs-Eintrag fehlt")
        app.tabBars.buttons["Suche"].tap()
        require(app.staticTexts["Noch nichts gesucht"].waitForExistence(timeout: 5), "Hinweis auf der leeren Suche fehlt")
        let field = app.searchFields.firstMatch
        tapWhenReady(field, "Suchfeld fehlt")
        field.typeText("artist test")
        let artist = app.buttons["search.artist.Test Artist"]
        tapWhenReady(artist, "Künstler wird bei vertauschten Wörtern nicht gefunden")
        tapWhenReady(app.buttons["artistAlbum.Unbekanntes Album"], "Künstlerseite öffnet nicht")
        shot("album")
        tapWhenReady(app.buttons["albumArtist"], "Künstler auf der Albumseite nicht antippbar")
        require(app.navigationBars["Test Artist"].waitForExistence(timeout: 5), "Albumseite führt nicht zum Künstler")

        // Tapping the open tab again goes back to the start of the search.
        app.tabBars.buttons["Suche"].tap()
        require(field.waitForExistence(timeout: 5), "Zurück zur Suche geht nicht")
        tapWhenReady(field, "Suchfeld fehlt")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        let clear = app.buttons["clearSearches"]
        require(clear.waitForExistence(timeout: 5), "Zuletzt gesucht fehlt")
        shot("zuletzt-gesucht")
        XCTAssertTrue(artist.exists, "Test Artist steht nicht unter Zuletzt gesucht")
        clear.tap()
        require(artist.waitForNonExistence(timeout: 5), "Löschen leert die Liste nicht")

        // A long title in the player, and from there to the artist.
        tapWhenReady(field, "Suchfeld fehlt")
        field.typeText("langer")
        tapWhenReady(app.buttons["search.song.Ein sehr langer Songtitel der nicht in eine Zeile passt"], "Langer Titel nicht gefunden")
        shot("suche")
        let mini = app.buttons["Nächster Titel"]
        tapWhenReady(app.buttons["Pause"], "Pause-Knopf im Mini-Player fehlt")
        openPlayer(from: mini)
        let playerArtist = app.buttons["playerArtist"]
        require(playerArtist.waitForExistence(timeout: 10), "Künstler im Player fehlt")
        shot("player")
        sleep(4)
        shot("player-titel-laeuft")
        tapWhenReady(playerArtist, "Künstler im Player nicht antippbar")
        require(app.navigationBars["Test Artist"].waitForExistence(timeout: 10), "Künstler im Player öffnet nicht die Künstlerseite")
        shot("kuenstler")

        // A single entry goes away with a swipe.
        app.tabBars.buttons["Suche"].tap()
        tapWhenReady(field, "Suchfeld fehlt")
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 20))
        require(clear.waitForExistence(timeout: 5), "Zuletzt gesucht fehlt nach dem Song")
        let song = app.buttons["search.song.Ein sehr langer Songtitel der nicht in eine Zeile passt"]
        require(song.waitForExistence(timeout: 5), "Song fehlt unter Zuletzt gesucht")
        song.swipeLeft()
        tapWhenReady(app.buttons["Entfernen"], "Entfernen fehlt nach dem Wischen")
        require(song.waitForNonExistence(timeout: 5), "Song ist nach dem Entfernen noch da")
    }

    /// Kept in the test result, so a run also shows how the screens look.
    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Taps the title area of the mini player, left of its buttons.
    private func openPlayer(from next: XCUIElement) {
        let ready = NSPredicate(format: "exists == true AND hittable == true")
        require(XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: next)], timeout: 10) == .completed,
                "Mini-Player nicht antippbar")
        next.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: -190, dy: 0)).tap()
    }

    private func waitUntilGone(_ element: XCUIElement) -> Bool {
        let gone = NSPredicate(format: "exists == false OR hittable == false")
        return XCTWaiter.wait(for: [expectation(for: gone, evaluatedWith: element)], timeout: 10) == .completed
    }

    /// Sheets slide in; a tap during the animation lands beside the target, so wait until it is hittable.
    private func tapWhenReady(_ element: XCUIElement, _ message: String) {
        let ready = NSPredicate(format: "exists == true AND hittable == true")
        require(XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: element)], timeout: 10) == .completed, message)
        element.tap()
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
