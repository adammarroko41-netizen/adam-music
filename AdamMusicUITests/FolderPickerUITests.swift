import XCTest

/// Goes through the system's own file picker: the chosen folder and file must really arrive in the app.
final class FolderPickerUITests: XCTestCase {
    private var app: XCUIApplication!
    /// The picker's content belongs to a process of its own on newer iOS versions.
    private let service = XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUICore.Service")
    private var picker: XCUIApplication { service.state == .runningForeground ? service : app }

    override func setUp() { continueAfterFailure = false }

    func testChosenPlaylistFileArrives() {
        launchIntoSettings()
        chooseFile()
        showsPlaylistOnce()
    }

    /// One after the other: the second choice must not be mixed up with the first.
    func testChosenFolderAndPlaylistFileArrive() {
        launchIntoSettings()
        tap(app.buttons["settings.addFolder"], "Ordner hinzufügen fehlt")
        openBackupsFolder()
        open()
        confirm("„backups“ hinzugefügt: 1 Playlist gefunden.")

        chooseFile()

        tap(app.buttons["settings.importFiles"], "Einzelne Dateien importieren fehlt")
        openBackupsFolder()
        tap(item("Neuer Song"), "Song fehlt oder ist nicht wählbar")
        open()
        confirm("1 Song importiert.")
        showsPlaylistOnce()
    }

    private func launchIntoSettings() {
        app = XCUIApplication()
        app.launchArguments = ["-uitest-library", "-uitest-picker"]
        app.launch()
        let settings = app.tabBars.buttons["Einstellungen"]
        require(settings.waitForExistence(timeout: 20), "Einstellungen fehlen")
        settings.tap()
    }

    private func chooseFile() {
        tap(app.buttons["settings.importBackup"], "Import fehlt")
        openBackupsFolder()
        tap(item("AR"), ".m3u8-Datei fehlt oder ist nicht wählbar")
        // Several files can be chosen, so the picker waits for „Open“.
        open()
        confirm("1 Playlist importiert.")
    }

    private func showsPlaylistOnce() {
        app.tabBars.buttons["Bibliothek"].tap()
        tap(app.buttons["Playlists"], "Playlists fehlt")
        require(app.buttons["playlist.AR"].waitForExistence(timeout: 5), "Playlist AR fehlt")
        XCTAssertEqual(app.buttons.matching(identifier: "playlist.AR").count, 1)
    }

    /// The picker opens where it was last, so walk down only as far as needed. Arrived once the file is visible.
    private func openBackupsFolder() {
        var steps: [String] = []
        for _ in 0..<15 {
            if item("AR").waitForExistence(timeout: 3) { return }
            if let name = visibleStep() {
                // On opening, the picker shows its overview and then jumps to the last folder: tap only once it rests.
                sleep(1)
                guard visibleStep() == name, item(name).isHittable else { continue }
                steps.append(name)
                item(name).tap()
                continue
            }
            let browse = picker.buttons["Browse"].firstMatch
            steps.append("Browse \(browse.exists)")
            if browse.exists, browse.isHittable { browse.tap() }
        }
        require(false, "Ordner backups in der Auswahl nicht erreicht: \(steps)")
    }

    private func visibleStep() -> String? { ["backups", "Adam Music", "On My iPhone"].first { item($0).exists } }

    /// iOS swallows a tap on „Open“ while its toolbar still changes, so tap again as long as the picker is there.
    private func open() {
        let button = picker.buttons["Open"].firstMatch
        tap(button, "Öffnen fehlt in der Auswahl")
        for _ in 0..<4 where !app.alerts.firstMatch.waitForExistence(timeout: 4) {
            if button.exists, button.isHittable { button.tap() }
        }
    }

    private func item(_ name: String) -> XCUIElement {
        picker.cells.matching(NSPredicate(format: "label BEGINSWITH %@ OR identifier BEGINSWITH %@", name, name)).firstMatch
    }

    private func confirm(_ message: String) {
        require(app.alerts.staticTexts[message].waitForExistence(timeout: 15), "Meldung fehlt: \(message)")
        app.alerts.buttons["OK"].tap()
    }

    private func tap(_ element: XCUIElement, _ message: String) {
        let ready = NSPredicate(format: "exists == true AND hittable == true AND enabled == true")
        require(XCTWaiter.wait(for: [expectation(for: ready, evaluatedWith: element)], timeout: 15) == .completed, message)
        element.tap()
    }

    private func require(_ condition: Bool, _ message: String, file: StaticString = #filePath, line: UInt = #line) {
        guard !condition else { return }
        let image = XCUIScreen.main.screenshot().image
        let size = CGSize(width: 300, height: 300 * image.size.height / image.size.width)
        let small = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.4) { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        XCTFail("\(message)\nservice \(service.state.rawValue)\nJPEG:\(small.base64EncodedString()):END\n"
                + (service.state == .runningForeground ? service.debugDescription : app.debugDescription), file: file, line: line)
    }
}
