import XCTest

/// Goes through the system's own file picker: the chosen folder and file must really arrive in the app.
final class FolderPickerUITests: XCTestCase {
    private var app: XCUIApplication!
    /// The picker's content belongs to a process of its own on newer iOS versions.
    private let service = XCUIApplication(bundleIdentifier: "com.apple.DocumentManagerUICore.Service")
    private var picker: XCUIApplication { service.state == .runningForeground ? service : app }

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
        tap(button("Open", "Öffnen"), "Öffnen fehlt in der Ordnerauswahl")
        confirm("„backups“ hinzugefügt: 1 Playlist gefunden.")

        tap(app.buttons["settings.importBackup"], "Import fehlt")
        openBackupsFolder()
        tap(item("AR"), ".m3u8-Datei fehlt oder ist nicht wählbar")
        // Several files can be chosen, so the picker waits for „Open“.
        tap(button("Open", "Öffnen"), "Öffnen fehlt in der Dateiauswahl")
        confirm("1 Playlist importiert.")

        app.tabBars.buttons["Bibliothek"].tap()
        tap(app.buttons["Playlists"], "Playlists fehlt")
        require(app.buttons["playlist.AR"].waitForExistence(timeout: 5), "Playlist AR fehlt")
        XCTAssertEqual(app.buttons.matching(identifier: "playlist.AR").count, 1)
    }

    /// The picker opens where it was last, so walk down only as far as needed. Arrived once the file is visible.
    private func openBackupsFolder() {
        var steps: [String] = []
        for _ in 0..<10 {
            if item("AR").waitForExistence(timeout: 3) { return }
            if let name = ["backups", "Adam Music", "On My iPhone", "Auf meinem iPhone"].first(where: { item($0).exists }) {
                steps.append(name)
                item(name).tap()
                continue
            }
            let browse = button("Browse", "Durchsuchen")
            steps.append("Browse \(browse.exists)")
            // By coordinate: isHittable fails the test while the picker is still sliding in. A missed tap is repeated.
            if browse.exists { browse.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        }
        require(false, "Ordner backups in der Auswahl nicht erreicht: \(steps)")
    }

    /// The picker speaks the device's language, not the app's.
    private func button(_ labels: String...) -> XCUIElement {
        picker.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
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
