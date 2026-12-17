import XCTest
@testable import AdamMusic

final class StoreTests: XCTestCase {
    private var dir: URL!
    private var store: Store!

    override func setUpWithError() throws {
        dir = try makeTempDir("store")
        store = Store(directory: dir)
    }

    func testUserDataRoundTrip() throws {
        var data = UserData()
        data.favorites = [SongID(rawValue: "isrc:A"): Date(timeIntervalSince1970: 5)]
        data.ownPlaylists = [OwnPlaylist(name: "Mix", songs: [SongID(rawValue: "isrc:A")])]
        data.importedPlaylists = [ImportedPlaylist(name: "Chill", entries: [ImportedEntry(title: "T", artist: "A")])]
        data.hiddenFolders = ["Old"]
        data.folderBookmark = Data([1, 2, 3])
        try store.save(data)
        let loaded = store.loadUserData()
        XCTAssertEqual(loaded.data, data)
        XCTAssertFalse(loaded.recovered)
    }

    func testMissingFileGivesEmptyData() {
        let loaded = store.loadUserData()
        XCTAssertEqual(loaded.data, UserData())
        XCTAssertFalse(loaded.recovered)
    }

    func testCorruptUserDataIsMovedAsideNotOverwritten() throws {
        let file = dir.appendingPathComponent("userdata.json")
        try Data("{ broken".utf8).write(to: file)
        let loaded = store.loadUserData()
        XCTAssertTrue(loaded.recovered)
        XCTAssertEqual(loaded.data, UserData())
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("userdata.corrupt-") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(try Data(contentsOf: dir.appendingPathComponent(aside[0])), Data("{ broken".utf8))
    }

    func testIndexRoundTripAndCorruptIndexIsEmpty() throws {
        let cache = IndexCache(files: [makeTrack("Song")])
        try store.save(cache)
        XCTAssertEqual(store.loadIndex(), cache)
        try Data("nope".utf8).write(to: dir.appendingPathComponent("index.json"))
        XCTAssertEqual(store.loadIndex(), IndexCache())
    }

    func testUserDataWithMissingKeysDecodes() throws {
        try Data(#"{"version":1,"hiddenFolders":["Old"]}"#.utf8).write(to: dir.appendingPathComponent("userdata.json"))
        let loaded = store.loadUserData()
        XCTAssertFalse(loaded.recovered)
        XCTAssertEqual(loaded.data.hiddenFolders, ["Old"])
    }
}
