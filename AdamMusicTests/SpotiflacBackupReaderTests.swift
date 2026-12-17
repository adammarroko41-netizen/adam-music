import XCTest
@testable import AdamMusic

final class SpotiflacBackupReaderTests: XCTestCase {
    /// Shape taken from SpotiFLAC's own test fixture (test/fixtures/collection_restore_contract.json).
    private let contract = #"""
    {"playlists": [
      {"id":"p1","name":"Chill","tracks":[
        {"key":"k1","track":{"id":"1","name":"First","artistName":"Artist A","albumName":"Al","isrc":"USAAA0000001","duration":201}},
        {"key":"k2","track":{"id":"2","name":"","artistName":"Nobody"}},
        {"key":"k3","track":{"id":"3","name":"Second","artistName":"Artist B","isrc":"","duration":185000}}
      ]},
      {"id":"empty"},
      {"id":"p2","name":"  Road  ","tracks":[]}
    ]}
    """#

    func testParsesPlaylistsInOrderAndSkipsBrokenEntries() throws {
        let lists = try XCTUnwrap(SpotiflacBackupReader.parse(jsonData: Data(contract.utf8)))
        XCTAssertEqual(lists.map(\.name), ["Chill", "Road"])
        XCTAssertEqual(lists[0].entries.map(\.title), ["First", "Second"])
        XCTAssertEqual(lists[0].entries[0].artist, "Artist A")
        XCTAssertEqual(lists[0].entries[0].isrc, "USAAA0000001")
        XCTAssertNil(lists[0].entries[1].isrc)
        XCTAssertEqual(lists[0].entries[0].durationSeconds, 201)
        XCTAssertEqual(lists[0].entries[1].durationSeconds, 185)
        XCTAssertEqual(lists[1].entries, [])
    }

    func testFindsPlaylistsNestedAsJSONString() throws {
        let wrapper = try JSONSerialization.data(withJSONObject: ["version": 2, "collections": contract])
        XCTAssertEqual(SpotiflacBackupReader.parse(jsonData: wrapper)?.map(\.name), ["Chill", "Road"])
    }

    func testReadsTrackJSONStrings() {
        let json = #"{"playlists":[{"name":"X","tracks":[{"track_key":"k","track_json":"{\"name\":\"T\",\"artistName\":\"A\"}"}]}]}"#
        XCTAssertEqual(SpotiflacBackupReader.parse(jsonData: Data(json.utf8))?.first?.entries.first?.title, "T")
    }

    func testReturnsNilWithoutPlaylists() {
        XCTAssertNil(SpotiflacBackupReader.parse(jsonData: Data(#"{"wishlist":[]}"#.utf8)))
        XCTAssertNil(SpotiflacBackupReader.parse(jsonData: Data("not json".utf8)))
    }

    func testReadsZipArchive() throws {
        let base = try makeTempDir("backup-zip")
        let src = base.appendingPathComponent("src/metadata", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try Data(contract.utf8).write(to: src.appendingPathComponent("collections.json"))
        try Data([0x89, 0x50]).write(to: src.appendingPathComponent("avatar.png"))
        let zip = base.appendingPathComponent("backup.zip")
        try zipDirectory(base.appendingPathComponent("src"), to: zip)
        XCTAssertEqual(try SpotiflacBackupReader.read(zipAt: zip).map(\.name), ["Chill", "Road"])
    }

    func testZipWithoutPlaylistsThrows() throws {
        let base = try makeTempDir("backup-empty")
        let src = base.appendingPathComponent("src", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try Data(#"{"a":1}"#.utf8).write(to: src.appendingPathComponent("other.json"))
        let zip = base.appendingPathComponent("backup.zip")
        try zipDirectory(src, to: zip)
        XCTAssertThrowsError(try SpotiflacBackupReader.read(zipAt: zip)) {
            XCTAssertEqual($0 as? BackupError, .noPlaylistsFound)
        }
    }

    func testNonZipThrowsUnreadable() throws {
        let file = try makeTempDir("backup-bad").appendingPathComponent("x.zip")
        try Data("nope".utf8).write(to: file)
        XCTAssertThrowsError(try SpotiflacBackupReader.read(zipAt: file)) {
            XCTAssertEqual($0 as? BackupError, .unreadableArchive)
        }
    }
}
