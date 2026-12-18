import XCTest
@testable import AdamMusic

final class LyricsTests: XCTestCase {
    func testStripsLRCTimestampsAndHeaderTags() {
        let raw = "[ar:Artist]\n[ti:Title]\n[00:12.34]Erste Zeile\n[00:15.00][01:15.00]Refrain\r\n[00:20.00]\n[00:21.5]Letzte"
        XCTAssertEqual(Lyrics.plain(raw), "Erste Zeile\nRefrain\n\nLetzte")
    }

    func testPlainLyricsStayUnchanged() {
        XCTAssertEqual(Lyrics.plain("Zeile [nicht entfernen]\nZwei"), "Zeile [nicht entfernen]\nZwei")
    }

    func testBlankLyricsAreNil() {
        XCTAssertNil(Lyrics.clean("  \n[00:01.00]\n"))
        XCTAssertNil(Lyrics.clean(nil))
    }

    func testReadsLyricsFromFLAC() async throws {
        let url = try makeTempDir("lyrics").appendingPathComponent("t.flac")
        try FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["TITLE=Song", "LYRICS=[00:01.00]Hallo\n[00:02.00]Welt"])))
            .write(to: url)
        let lyrics = await MetadataReader.lyrics(url: url)
        XCTAssertEqual(lyrics, "Hallo\nWelt")
    }

    func testUnsyncedLyricsKeyIsAccepted() async throws {
        let url = try makeTempDir("lyrics").appendingPathComponent("u.flac")
        try FLACBuilder.file(
            FLACBuilder.block(type: 0, FLACBuilder.streamInfo(sampleRate: 44_100, totalSamples: 441_000)),
            FLACBuilder.block(type: 4, last: true, FLACBuilder.vorbis(["UNSYNCEDLYRICS=Nur Text"])))
            .write(to: url)
        let lyrics = await MetadataReader.lyrics(url: url)
        XCTAssertEqual(lyrics, "Nur Text")
    }
}
