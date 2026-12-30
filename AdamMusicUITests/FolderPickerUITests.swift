import XCTest

/// Goes through the system's own file picker: the chosen folder and file must really arrive in the app.
final class FolderPickerUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() { continueAfterFailure = false }

    func testChosenFolderAndPlaylistFileArrive() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library", "-uitest-picker"]
        app.launch()
        let settings = app.tabBars.buttons["Einstellungen"]
        require(settings.waitForExistence(timeout: 20), "Einstellungen fehlen")
        settings.tap()

        tap(app.buttons["settings.addFolder"], "Ordner hinzufügen fehlt")
        openBackupsFolder()
        tap(app.buttons["Open"].firstMatch, "Öffnen fehlt in der Ordnerauswahl")
        confirm("„backups“ hinzugefügt: 1 Playlist gefunden.")

        tap(app.buttons["settings.importBackup"], "Import fehlt")
        openBackupsFolder()
        tap(item("AR"), ".m3u8-Datei fehlt oder ist nicht wählbar")
        let open = app.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 3), open.isHittable { open.tap() }
        confirm("1 Playlist importiert.")

        app.tabBars.buttons["Bibliothek"].tap()
        tap(app.buttons["Playlists"], "Playlists fehlt")
        require(app.buttons["playlist.AR"].waitForExistence(timeout: 5), "Playlist AR fehlt")
        XCTAssertEqual(app.buttons.matching(identifier: "playlist.AR").count, 1)
    }

    /// The picker opens where it was last, so walk down only as far as needed.
    private func openBackupsFolder() {
        let done = app.navigationBars["backups"]
        for _ in 0..<8 {
            if done.waitForExistence(timeout: 3) { return }
            if item("backups").exists { item("backups").tap(); continue }
            if item("Adam Music").exists { item("Adam Music").tap(); continue }
            if item("On My iPhone").exists { item("On My iPhone").tap(); continue }
            let browse = app.buttons["Browse"].firstMatch
            if browse.exists, browse.isHittable { browse.tap() }
        }
        require(false, "Ordner backups in der Auswahl nicht erreicht")
    }

    private func item(_ name: String) -> XCUIElement {
        app.cells.matching(NSPredicate(format: "label BEGINSWITH %@ OR identifier BEGINSWITH %@", name, name)).firstMatch
    }

    private func confirm(_ message: String) {
        require(app.alerts.staticTexts[message].waitForExistence(timeout: 15), "Meldung fehlt: \(message)")
        app.alerts.buttons["OK"].tap()
    }

    private func tap(_ element: XCUIElement, _ message: String) {
        let ready = NSPredicate(format: "exists == true AND hittable == true")
        require(XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: element)], timeout: 15) == .completed, message)
        element.tap()
    }

    private func require(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        if !condition { XCTFail("\(message)\n\(app.debugDescription)", file: file, line: line) }
    }
}
